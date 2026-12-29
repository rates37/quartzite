open! Base
open Hardcaml
open Signal
open Quartzite

(* MAX 10 user flash memory through the On-Chip Flash IP (altera_onchip_flash) in its
   parallel incrementing-burst configuration. The IP has two Avalon-MM slaves: a data
   slave that reads and programs words and a control slave with a status and a control
   register. [Make.create] drives both.

   Sector geometry differs between parts so this is a functor over [Part.t]. *)
let primitive = "altera_onchip_flash"
let data_bits = 32

(* setup_fsm_cycle_info in altera_onchip_flash_hw_proc.tcl warns above this and computes
   its flash timing as if the clock ran at it. *)
let max_clock_hz = 116_000_000

let message_policy =
  Message_policy.create
    [ Message_policy.allow
        10036
        ~because:
          "read_count is assigned and never read in \
           altera_onchip_flash_avmm_data_controller.v, and the constant wires Hardcaml \
           leaves for unused outputs"
    ]
;;

module Ports (Spec : sig
    val address_bits : int
  end) =
struct
  module I = struct
    type 'a t =
      { clk_clk : 'a
      ; reset_reset_n : 'a
      ; data_address : 'a [@bits Spec.address_bits]
      ; data_read : 'a
      ; data_write : 'a
      ; data_writedata : 'a [@bits data_bits]
      ; data_burstcount : 'a [@bits 2]
      ; csr_address : 'a
      ; csr_read : 'a
      ; csr_write : 'a
      ; csr_writedata : 'a [@bits 32]
      }
    [@@deriving hardcaml]
  end

  module O = struct
    type 'a t =
      { data_readdata : 'a [@bits data_bits]
      ; data_readdatavalid : 'a
      ; data_waitrequest : 'a
      ; csr_readdata : 'a [@bits 32]
      }
    [@@deriving hardcaml]
  end
end

let entity = "user_flash"

(* Cycles the model takes to write a word. The flash takes about 95 us. *)
let model_write_cycles = 64

(* The control slave's registers. *)
let status_register = gnd
let control_register = vdd

(* The control register from the top: 2 bits of erase state (read only), 2 unused, 5 of
   write protection (one per sector, 1 is protected), 3 of sector number and 20 of page
   address. A sector number other than 7 erases that sector. All ones in the low 23 bits
   erases nothing. *)
module Control = struct
  let protection_bits = 5
  let no_sector = ones 3

  let word ~protection ~sector =
    concat_msb [ zero 2; ones 2; protection; sector; ones 20 ]
  ;;

  let erase_state word = word.:[31, 30]
  let protection word = word.:[27, 23]
  let sector word = word.:[22, 20]
end

(* Status register's low bits. *)
module Status = struct
  let busy word = word.:[1, 0]
  let write_passed word = word.:(3)
  let erase_passed word = word.:(4)
end

(* The system holds a clock source and the IP, cut to the parameters that differ from the
   IP's defaults and the device ones.

   The three configuration flash sectors are Hidden. They are outside the data slave's
   addresses and the IP will refuse to program/erase them. *)
let qsys ~device ~clock_hz =
  let speed_grade = Jtag_master.speed_grade device in
  [%string
    {|<?xml version="1.0" encoding="UTF-8"?>
<system name="$${FILENAME}">
 <component name="$${FILENAME}" displayName="$${FILENAME}" version="1.0" description="" tags="" categories="" />
 <parameter name="device" value="%{device}" />
 <parameter name="deviceFamily" value="MAX 10" />
 <parameter name="deviceSpeedGrade" value="%{speed_grade}" />
 <parameter name="fabricMode" value="QSYS" />
 <parameter name="hdlLanguage" value="VERILOG" />
 <interface name="clk" internal="clk.clk_in" type="clock" dir="end" />
 <interface name="csr" internal="flash.csr" type="avalon" dir="end" />
 <interface name="data" internal="flash.data" type="avalon" dir="end" />
 <interface name="reset" internal="clk.clk_in_reset" type="reset" dir="end" />
 <module name="clk" kind="clock_source" version="18.1" enabled="1">
  <parameter name="clockFrequency" value="%{clock_hz#Int}" />
  <parameter name="clockFrequencyKnown" value="true" />
  <parameter name="inputClockFrequency" value="0" />
  <parameter name="resetSynchronousEdges" value="NONE" />
 </module>
 <module name="flash" kind="altera_onchip_flash" version="18.1" enabled="1">
  <parameter name="AUTO_CLOCK_RATE" value="%{clock_hz#Int}" />
  <parameter name="CONFIGURATION_MODE" value="Single Uncompressed Image with Memory Initialization" />
  <parameter name="DATA_INTERFACE" value="Parallel" />
  <parameter name="DEVICE_FAMILY" value="MAX 10" />
  <parameter name="PART_NAME" value="%{device}" />
  <parameter name="READ_BURST_COUNT" value="2" />
  <parameter name="READ_BURST_MODE" value="Incrementing" />
  <parameter name="SECTOR_ACCESS_MODE" value="Read and write,Read and write,Hidden,Hidden,Hidden" />
  <parameter name="initFlashContent" value="false" />
 </module>
 <connection kind="clock" version="18.1" start="clk.clk" end="flash.clk" />
 <connection kind="reset" version="18.1" start="clk.clk_reset" end="flash.nreset" />
</system>
|}]
;;

module State = struct
  type t =
    | Start
    | Idle
    | Read_request
    | Read_wait
    | Unlock
    | Unlock_wait
    | Write_request
    | Erase_command
    | Erase_poll
    | Erase_wait
    | Status_request
    | Status_wait
    | Lock
  [@@deriving sexp_of, compare, enumerate]
end

module Make (P : sig
    val part : Part.t

    val memory_initialisation_assignments : (string * string) list
  end) =
struct
  let primitive = primitive
  let data_bits = data_bits
  let max_clock_hz = max_clock_hz
  let message_policy = message_policy

  let sector_bits =
    List.map P.part.ufm_sector_kilobits ~f:(fun kilobits -> kilobits * 1024)
  ;;

  let total_bits = List.fold sector_bits ~init:0 ~f:( + )
  let address_bits = Int.ceil_log2 (total_bits / data_bits)
  let erase_sector_bits = Int.max 1 (Int.ceil_log2 (List.length sector_bits))

  module Ports = Ports (struct
      let address_bits = address_bits
    end)

  module I = struct
    type 'a t =
      { address : 'a [@bits address_bits]
      ; read : 'a
      ; write : 'a
      ; writedata : 'a [@bits data_bits]
      ; erase : 'a
      ; erase_sector : 'a [@bits erase_sector_bits]
      }
    [@@deriving hardcaml]
  end

  module O = struct
    type 'a t =
      { ready : 'a
      ; readdata : 'a [@bits data_bits]
      ; readdata_valid : 'a
      ; finished : 'a
      ; failed : 'a
      }
    [@@deriving hardcaml]
  end

  (* One bit per sector for the control register. User flash sectors come first. *)
  let user_sectors =
    List.init Control.protection_bits ~f:(fun sector ->
      if sector < List.length sector_bits then vdd else gnd)
    |> concat_lsb
  ;;

  (* The first and last word address of each sector. *)
  let sector_ranges =
    List.folding_map sector_bits ~init:0 ~f:(fun first bits ->
      let next = first + (bits / data_bits) in
      next, (first, next - 1))
  ;;

  module Model_state = struct
    type t =
      | Idle
      | Read_accept
      | Read_data
      | Writing
      | Write_accept
      | Erasing
      | Settle
    [@@deriving sexp_of, compare, enumerate]
  end

  (* A stand-in for the IP in a flattened scope with the behaviour [create] depends on,
     from the IP's Verilog and from a DE10-Lite:

     - a control write is dropped while the status register reads busy, which it does for
       a few cycles after the data slave answers
     - a protected sector is not written or erased and the status says it failed
     - a write clears bits and never sets one, and fails if it had to

     The memory holds the complement of the flash, so that its power-up value of zero is an
     erased flash. It doesn't have a clear. *)
  let model ~contents ~(domain : Domain.t) (ports : Signal.t Ports.I.t)
    : Signal.t Ports.O.t
    =
    let words = total_bits / data_bits in
    List.iter contents ~f:(fun (address, (_ : int)) ->
      if address < 0 || address >= words
      then
        raise_s [%message "The user flash has no such word" (address : int) (words : int)]);
    let spec = Domain.reg_spec domain in
    let state = Always.State_machine.create (module Model_state) spec ~enable:vdd in
    let count = Always.Variable.reg spec ~width:address_bits in
    let last = Always.Variable.reg spec ~width:address_bits in
    let unlocked = Always.Variable.reg spec ~width:Control.protection_bits in
    let erase_sector = Always.Variable.reg spec ~width:3 in
    let erase_state = Always.Variable.reg spec ~width:2 in
    let reads_control = Always.Variable.reg spec ~width:1 in
    let write_passed = Always.Variable.reg spec ~width:1 in
    let erase_passed = Always.Variable.reg spec ~width:1 in
    let busy =
      let code n = of_int ~width:2 n in
      reg
        spec
        (mux2
           (state.is Idle)
           (code 0)
           (mux2
              (state.is Erasing)
              (code 1)
              (mux2 (state.is Writing |: state.is Write_accept) (code 2) (code 3))))
    in
    let idle = busy ==:. 0 in
    (* Writes [contents] during the power-on reset, one word a cycle. *)
    let load_bits = Int.ceil_log2 (List.length contents + 2) in
    let load_index =
      reg_fb (Reg_spec.create () ~clock:domain.clock) ~width:load_bits ~f:(fun index ->
        mux2 (index ==:. List.length contents) index (index +:. 1))
    in
    let loading = load_index <:. List.length contents in
    let loaded ~width f =
      mux
        load_index
        (List.map contents ~f:(fun entry -> of_int ~width (f entry))
         @ [ zero width; zero width ])
    in
    let address = mux2 (state.is Erasing) count.value ports.data_address in
    let stored_write = wire data_bits in
    let write_enable = wire 1 in
    let stored =
      memory
        words
        ~write_port:
          { write_clock = domain.clock
          ; write_address = mux2 loading (loaded ~width:address_bits fst) address
          ; write_enable = loading |: write_enable
          ; write_data = mux2 loading ~:(loaded ~width:data_bits snd) stored_write
          }
        ~read_address:address
    in
    let value = ~:stored in
    let in_sector (first, last) address = address >=:. first &: (address <=:. last) in
    let address_unlocked =
      List.mapi sector_ranges ~f:(fun sector range ->
        in_sector range ports.data_address &: unlocked.value.:(sector))
      |> reduce ~f:( |: )
    in
    let sector_is sector = erase_sector.value ==:. sector + 1 in
    let sector_unlocked =
      List.mapi sector_ranges ~f:(fun sector (_ : int * int) ->
        sector_is sector &: unlocked.value.:(sector))
      |> reduce ~f:( |: )
    in
    let sector_bound f =
      List.foldi sector_ranges ~init:(zero address_bits) ~f:(fun sector otherwise range ->
        mux2 (sector_is sector) (of_int ~width:address_bits (f range)) otherwise)
    in
    let written = state.is Writing &: (count.value ==:. 0) in
    write_enable <== (state.is Erasing |: (written &: address_unlocked));
    stored_write
    <== mux2 (state.is Erasing) (zero data_bits) (stored |: ~:(ports.data_writedata));
    let control_write = ports.csr_write &: ports.csr_address in
    let new_sector = Control.sector ports.csr_writedata in
    Always.(
      compile
        [ when_ ports.csr_read [ reads_control <-- ports.csr_address ]
        ; when_
            control_write
            [ unlocked <-- ~:(Control.protection ports.csr_writedata)
            ; when_
                (idle &: (erase_state.value ==:. 0) &: (new_sector <>: Control.no_sector))
                [ erase_sector <-- new_sector; erase_state <--. 1 ]
            ]
        ; when_ (erase_state.value ==:. 1 &: (busy ==:. 1)) [ erase_state <--. 2 ]
        ; when_ (erase_state.value ==:. 2 &: idle) [ erase_state <--. 0 ]
        ; state.switch
            [ ( Idle
              , [ count <--. model_write_cycles - 1
                ; if_
                    (erase_state.value ==:. 1)
                    [ (* A refused erase still passes through the busy status. *)
                      count
                      <-- mux2 sector_unlocked (sector_bound fst) (zero address_bits)
                    ; last <-- mux2 sector_unlocked (sector_bound snd) (zero address_bits)
                    ; erase_passed <-- sector_unlocked
                    ; if_
                        sector_unlocked
                        [ state.set_next Erasing ]
                        [ erase_state <--. 0; state.set_next Settle ]
                    ]
                  @@ elif (ports.data_read &: ~:loading) [ state.set_next Read_accept ]
                  @@ elif (ports.data_write &: ~:loading) [ state.set_next Writing ] []
                ] )
            ; Read_accept, [ state.set_next Read_data ]
            ; Read_data, [ count <--. 3; state.set_next Settle ]
            ; ( Writing
              , [ count <-- count.value -:. 1
                ; when_
                    written
                    [ write_passed
                      <-- (address_unlocked &: (ports.data_writedata &: ~:value ==:. 0))
                    ; state.set_next Write_accept
                    ]
                ] )
            ; Write_accept, [ count <--. 3; state.set_next Settle ]
            ; ( Erasing
              , [ count <-- count.value +:. 1
                ; when_
                    (count.value ==: last.value)
                    [ count <--. 3; state.set_next Settle ]
                ] )
            ; ( Settle
              , [ count <-- count.value -:. 1
                ; when_ (count.value ==:. 0) [ state.set_next Idle ]
                ] )
            ]
        ]);
    let control =
      concat_msb
        [ erase_state.value; ones 2; ~:(unlocked.value); erase_sector.value; ones 20 ]
    in
    let status =
      concat_msb [ ones 27; erase_passed.value; write_passed.value; vdd; busy ]
    in
    { data_readdata = reg spec ~enable:(state.is Read_accept) value
    ; data_readdatavalid = state.is Read_data
    ; data_waitrequest = ~:(state.is Read_accept |: state.is Write_accept)
    ; csr_readdata = mux2 reads_control.value control status
    }
  ;;

  let create
        ?(instance = "user_flash")
        ?(contents = [])
        scope
        ~device
        ~(domain : Domain.t)
        (i : Signal.t I.t)
    =
    if domain.spec.frequency_hz > max_clock_hz
    then
      raise_s
        [%message
          "The user flash cannot run on a clock this fast"
            ~clock:(domain.spec : Clock.t)
            (max_clock_hz : int)
            ~hint:"make a slower domain with the PLL"];
    let module Instance = External_rtl.Make (struct
        let entity = entity

        let sources =
          [ External_rtl.Source.generated
              ~name:(entity ^ ".qsys")
              ~contents:(qsys ~device ~clock_hz:domain.spec.frequency_hz)
          ]
        ;;

        module I = Ports.I
        module O = Ports.O
      end)
    in
    List.iter P.memory_initialisation_assignments ~f:(fun (name, value) ->
      Build_inputs.contribute (Build_inputs.global_assignment ~name ~value));
    (* The flash block has its own oscillator and derive_pll_clocks creates its clock. *)
    Build_inputs.contribute (Build_inputs.sdc [ Sdc.Derive_pll_clocks ]);
    let spec = Domain.reg_spec domain in
    let ip = Ports.O.Of_signal.wires () in
    let state = Always.State_machine.create (module State) spec ~enable:vdd in
    let address = Always.Variable.reg spec ~width:address_bits in
    let writedata = Always.Variable.reg spec ~width:data_bits in
    let erase_sector = Always.Variable.reg spec ~width:erase_sector_bits in
    let erasing = Always.Variable.reg spec ~width:1 in
    let changing = Always.Variable.reg spec ~width:1 in
    let started = Always.Variable.reg spec ~width:1 in
    let passed = Always.Variable.reg spec ~width:1 in
    Always.(
      compile
        [ state.switch
            [ (* The IP leaves reset a few cycles after [domain.clear] falls and drops
                 control writes before then. A read is held off until it is out so one
                 read whose data is not reported comes first. *)
              Start, [ changing <-- gnd; state.set_next Read_request ]
            ; ( Idle
              , [ address <-- i.address
                ; writedata <-- i.writedata
                ; erase_sector <-- i.erase_sector
                ; erasing <-- ~:(i.write)
                ; changing <-- ~:(i.read)
                ; if_
                    i.read
                    [ state.set_next Read_request ]
                    [ when_ (i.write |: i.erase) [ state.set_next Unlock ] ]
                ] )
            ; Read_request, [ when_ ~:(ip.data_waitrequest) [ state.set_next Read_wait ] ]
            ; Read_wait, [ when_ ip.data_readdatavalid [ state.set_next Status_request ] ]
            ; Unlock, [ state.set_next Unlock_wait ]
            ; (* The write protection reaches the IP's sector check through a register. *)
              ( Unlock_wait
              , [ if_
                    erasing.value
                    [ state.set_next Erase_command ]
                    [ state.set_next Write_request ]
                ] )
            ; ( Write_request
              , [ when_ ~:(ip.data_waitrequest) [ state.set_next Status_request ] ] )
            ; Erase_command, [ state.set_next Erase_poll ]
            ; Erase_poll, [ state.set_next Erase_wait ]
            ; ( Erase_wait
              , [ when_
                    (Control.erase_state ip.csr_readdata ==:. 0)
                    [ state.set_next Status_request ]
                ] )
            ; Status_request, [ state.set_next Status_wait ]
            ; (* The IP drops an erase command while its status is busy which lasts for a
                 few cycles after the data slave has answered. *)
              ( Status_wait
              , [ passed
                  <-- mux2
                        erasing.value
                        (Status.erase_passed ip.csr_readdata)
                        (Status.write_passed ip.csr_readdata)
                ; when_
                    (Status.busy ip.csr_readdata ==:. 0)
                    [ started <-- vdd
                    ; if_ changing.value [ state.set_next Lock ] [ state.set_next Idle ]
                    ]
                ] )
            ; Lock, [ state.set_next Idle ]
            ]
        ]);
    let in_state = state.is in
    let any_state states = List.map states ~f:in_state |> reduce ~f:( |: ) in
    let protection = mux2 (in_state Lock) (ones Control.protection_bits) ~:user_sectors in
    let sector =
      (* The IP numbers sectors from 1. *)
      mux2 (in_state Erase_command) (uresize erase_sector.value 3 +:. 1) Control.no_sector
    in
    let o =
      Instance.create
        ~instance
        ~simulation_model:(model ~contents ~domain)
        scope
        { Ports.I.clk_clk = domain.clock
        ; reset_reset_n = ~:(domain.clear)
        ; data_address = address.value
        ; data_read = in_state Read_request
        ; data_write = in_state Write_request
        ; data_writedata = writedata.value
        ; data_burstcount = of_int ~width:2 1
        ; csr_address =
            mux2
              (any_state [ Status_request; Status_wait ])
              status_register
              control_register
        ; csr_read = any_state [ Erase_poll; Erase_wait; Status_request; Status_wait ]
        ; csr_write = any_state [ Unlock; Erase_command; Lock ]
        ; csr_writedata = Control.word ~protection ~sector
        }
    in
    Ports.O.iter2 ip o ~f:( <== );
    { O.ready = in_state Idle
    ; readdata = ip.data_readdata
    ; readdata_valid = ip.data_readdatavalid &: started.value
    ; finished = in_state Lock
    ; failed = in_state Lock &: ~:(passed.value)
    }
  ;;
end
