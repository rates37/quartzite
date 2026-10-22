open! Base
open Hardcaml
open Quartzite

module Chip = struct
  type t =
    { t_rcd : float
    ; t_rp : float
    ; t_ras : float
    ; t_rc : float
    ; t_wr : float
    ; t_mrd : float
    ; t_ac : float
    ; t_oh : float
    ; t_setup : float
    ; t_hold : float
    ; refresh_rows : int
    ; refresh_period_ms : float
    ; power_up_us : float
    ; power_up_refreshes : int
    }
  [@@deriving sexp_of]

  let is42s16320d_7 =
    { t_rcd = 18.
    ; t_rp = 18.
    ; t_ras = 42.
    ; t_rc = 60.
    ; t_wr = 14.
    ; t_mrd = 14.
    ; t_ac = 5.4
    ; t_oh = 2.7
    ; t_setup = 1.5
    ; t_hold = 0.8
    ; refresh_rows = 8192
    ; refresh_period_ms = 64.
    ; power_up_us = 200.
    ; power_up_refreshes = 8
    }
  ;;
end

let controller_hz = 100_000_000

module Clock = struct
  type t =
    { domain : Domain.t
    ; chip_clock : Signal.t
    ; sdc_names : (string * string) option
      (* The controller clock's name and the pattern of the PLL pin the chip's clock comes
       from. *)
    }

  let create
        (module Pll : Pll_intf.S)
        ?(instance = "sdram_pll")
        ?(chip_shift_ns = -3.0)
        scope
        ~(reference : Domain.t)
    =
    let period_ns = 1e9 /. Int.to_float controller_hz in
    let config =
      Pll.Config.create
        ~input:reference.spec
        ~outputs:
          [ Pll.Output.create ~frequency_hz:controller_hz ()
          ; Pll.Output.create
              ~phase_degrees:(chip_shift_ns /. period_ns *. 360.)
              ~frequency_hz:controller_hz
              ()
          ]
        ()
      |> function
      | Ok config -> config
      | Error error ->
        raise_s
          [%message
            "The PLL cannot make the SDRAM clocks"
              ~reference:(reference.spec : Clock.t)
              (error : Error.t)]
    in
    let pll =
      Pll.create ~instance scope config ~clock:reference.clock ~areset:reference.clear
    in
    let output n = Printf.sprintf "*%s|auto_generated|pll1|clk[%d]" instance n in
    Build_inputs.contribute
      (Build_inputs.sdc
         [ Sdc.Asynchronous_clock_groups [ [ reference.spec.name ]; [ output 0 ] ] ]);
    { domain = List.hd_exn pll.domains
    ; chip_clock = List.nth_exn pll.clocks 1
    ; sdc_names = Some (output 0, output 1)
    }
  ;;

  let of_domain (domain : Domain.t) =
    { domain; chip_clock = domain.clock; sdc_names = None }
  ;;

  let domain t = t.domain
  let chip_clock t = t.chip_clock
end

(* The chip's commands, as the levels of [cs_n, ras_n, cas_n, we_n]. *)
module Command = struct
  type t =
    | Nop
    | Active
    | Read
    | Write
    | Precharge
    | Refresh
    | Load_mode
  [@@deriving sexp_of, compare, enumerate]

  let pins = function
    | Nop -> 0b0111
    | Active -> 0b0011
    | Read -> 0b0101
    | Write -> 0b0100
    | Precharge -> 0b0010
    | Refresh -> 0b0001
    | Load_mode -> 0b0000
  ;;

  (* [None] for a pattern the controller never sends, e.g., BURST TERMINATE. *)
  let of_pins ~cs_n ~ras_n ~cas_n ~we_n =
    if cs_n
    then Some Nop
    else (
      let bits =
        (Bool.to_int ras_n lsl 2) lor (Bool.to_int cas_n lsl 1) lor Bool.to_int we_n
      in
      List.find all ~f:(fun command -> pins command land 0b0111 = bits))
  ;;

  let name t = Sexp.to_string (sexp_of_t t) |> String.uppercase
end

let combine_all contributions = List.reduce_exn contributions ~f:Build_inputs.combine

let message_policy =
  Message_policy.create
    [ Message_policy.allow
        15064
        ~because:
          "the SDRAM's clock pin is a PLL output that reaches the pin through ordinary \
           routing. The pins are timed against the clock as it leaves that pin, so the \
           timing report's margins include that routing"
    ]
;;

(* Each backend refreshes a little more often than the average the chip needs. *)
let refresh_margin = 0.95

let cycles ~clock_hz ns =
  Int.max 1 (Float.iround_up_exn (ns *. Int.to_float clock_hz /. 1e9))
;;

module Make (Config : sig
    val data_bits : int
    val row_bits : int
    val column_bits : int
    val bank_bits : int
    val chips : int
    val cas_latency : int
    val chip : Chip.t
    val pins : Pin.t list
  end) =
struct
  let () =
    if Config.data_bits % 8 <> 0
    then raise_s [%message "SDRAM data is whole bytes" (Config.data_bits : int)];
    if Config.chips < 1 || Config.data_bits % (8 * Config.chips) <> 0
    then
      raise_s
        [%message
          "SDRAM chips side by side each take whole bytes of the data pins"
            (Config.chips : int)
            (Config.data_bits : int)];
    if Config.cas_latency < 2 || Config.cas_latency > 3
    then raise_s [%message "SDRAM CAS latency is 2 or 3" (Config.cas_latency : int)]
  ;;

  let address_bits = Config.row_bits + Config.bank_bits + Config.column_bits
  let bytes = Config.data_bits / 8
  let capacity_bytes = (1 lsl address_bits) * bytes
  let addr_bits = Int.max Config.row_bits 11

  module Request = struct
    type 'a t =
      { valid : 'a
      ; write : 'a
      ; address : 'a [@bits address_bits]
      ; writedata : 'a [@bits Config.data_bits]
      ; byteenable : 'a [@bits bytes]
      }
    [@@deriving sexp_of, hardcaml]
  end

  module Response = struct
    type 'a t =
      { readdata : 'a [@bits Config.data_bits]
      ; readdatavalid : 'a
      ; ready : 'a
      }
    [@@deriving sexp_of, hardcaml]
  end

  module I = struct
    type 'a t = { dq : 'a [@bits Config.data_bits] [@rtlname "dram_dq_i"] }
    [@@deriving sexp_of, hardcaml]
  end

  module O = struct
    type 'a t =
      { addr : 'a [@bits addr_bits] [@rtlname "dram_addr"]
      ; ba : 'a [@bits Config.bank_bits] [@rtlname "dram_ba"]
      ; cas_n : 'a [@rtlname "dram_cas_n"]
      ; cke : 'a [@rtlname "dram_cke"]
      ; clk : 'a [@rtlname "dram_clk"]
      ; cs_n : 'a [@rtlname "dram_cs_n"]
      ; dq : 'a [@bits Config.data_bits] [@rtlname "dram_dq_o"]
      ; dq_oe : 'a [@bits Config.data_bits] [@rtlname "dram_dq_oe"]
      ; dqm : 'a [@bits bytes] [@rtlname "dram_dqm"]
      ; ras_n : 'a [@rtlname "dram_ras_n"]
      ; we_n : 'a [@rtlname "dram_we_n"]
      }
    [@@deriving sexp_of, hardcaml]
  end

  let () =
    let widths =
      ("dram_dq", Config.data_bits)
      :: List.filter (O.to_list O.port_names_and_widths) ~f:(fun (port, _) ->
        not (String.is_prefix port ~prefix:"dram_dq_"))
    in
    List.iter widths ~f:(fun (port, width) ->
      let pins =
        List.count Config.pins ~f:(fun (pin : Pin.t) -> String.equal pin.port port)
      in
      if pins <> width
      then
        raise_s
          [%message
            "The SDRAM pins do not match the ports"
              (port : string)
              (width : int)
              (pins : int)]);
    List.iter Config.pins ~f:(fun (pin : Pin.t) ->
      if not (List.Assoc.mem widths pin.port ~equal:String.equal)
      then raise_s [%message "An SDRAM pin is on no port" (pin : Pin.t)])
  ;;

  let pin_groups = [ "sdram", Config.pins ]
  let sdc_constraints = []

  let tristate_ports =
    [ { Tristate_wrapper.Port.pad = "dram_dq"
      ; width = Config.data_bits
      ; input = "dram_dq_i"
      ; output = "dram_dq_o"
      ; output_enable = "dram_dq_oe"
      }
    ]
  ;;

  let ports_of names =
    List.filter Config.pins ~f:(fun (pin : Pin.t) ->
      List.mem names pin.port ~equal:String.equal)
    |> Pin.port_patterns
  ;;

  (* [dram_cs_n] is low in every command the controller sends, so it has no register to
     place in an I/O cell and no path to constrain. *)
  let output_ports =
    ports_of
      [ "dram_addr"
      ; "dram_ba"
      ; "dram_cas_n"
      ; "dram_cke"
      ; "dram_dq"
      ; "dram_dqm"
      ; "dram_ras_n"
      ; "dram_we_n"
      ]
  ;;

  let chip_clock_name = "sdram_clock"

  (* Constrains the pins against the chip's clock at [dram_clk], and places each pin
     register in its I/O cell. *)
  let constraints (clocks : Clock.t) =
    match clocks.sdc_names with
    | None -> ()
    | Some (controller_clock, chip_pll_output) ->
      let chip = Config.chip in
      let data = ports_of [ "dram_dq" ] in
      Build_inputs.contribute
        (combine_all
           ([ Build_inputs.sdc
                [ Sdc.Create_generated_clock
                    { name = chip_clock_name
                    ; source =
                        Raw
                          (Printf.sprintf
                             "[get_pins -compatibility_mode {%s}]"
                             chip_pll_output)
                    ; target = Ports [ "dram_clk" ]
                    ; multiply_by = None
                    ; divide_by = None
                    ; phase_degrees = None
                    ; invert = false
                    }
                ; Sdc.Output_delay
                    { clock = chip_clock_name
                    ; min_ns = -.chip.t_hold
                    ; max_ns = chip.t_setup
                    ; ports = output_ports
                    ; add_delay = false
                    }
                ; Sdc.Input_delay
                    { clock = chip_clock_name
                    ; min_ns = chip.t_oh
                    ; max_ns = chip.t_ac
                    ; ports = data
                    ; add_delay = false
                    }
                  (* Read data launched by one of the chip's clock edges is captured on
                     the controller's second edge after it. The first is only 3 ns later,
                     before the data can arrive. [create]'s read latency counts the same
                     edge, and the model drives the data for it. The hold check stays on
                     the edge before the capture edge, where the previous word is
                     captured, so the hold multiplier is 0. The default, setup minus 1,
                     would check an edge a cycle too early. *)
                ; Sdc.multicycle
                    ~from_:(Ports data)
                    ~to_:(Clocks [ controller_clock ])
                    ~setup:2
                    ~hold:0
                    ()
                ]
            ]
            @ List.map
                [ "FAST_OUTPUT_REGISTER", output_ports
                ; "FAST_OUTPUT_ENABLE_REGISTER", data
                ; "FAST_INPUT_REGISTER", data
                ]
                ~f:(fun (name, ports) ->
                  combine_all
                    (List.map ports ~f:(fun port ->
                       Build_inputs.instance_assignment ~name ~value:"ON" ~to_:port)))))
  ;;

  let create (clocks : Clock.t) (request : Signal.t Request.t) ~(dq : Signal.t I.t) =
    let open Signal in
    Request.iter2 request Request.port_widths ~f:(fun signal expected ->
      if width signal <> expected
      then
        raise_s
          [%message
            "An SDRAM request has the wrong widths"
              ~request:(Request.map request ~f:width : int Request.t)
              ~expected:(Request.port_widths : int Request.t)]);
    let domain = clocks.domain in
    let clock_hz = domain.spec.frequency_hz in
    let chip = Config.chip in
    let cycles ns = cycles ~clock_hz ns in
    let spec = Domain.reg_spec domain in
    constraints clocks;
    (* The gaps after each command, in cycles counted from that command. *)
    let t_rcd = cycles chip.t_rcd in
    let t_rp = cycles chip.t_rp in
    let t_ras = cycles chip.t_ras in
    let t_rc = cycles chip.t_rc in
    let t_mrd = cycles chip.t_mrd in
    (* The last data written to PRECHARGE, counted from the WRITE. *)
    let t_wr = cycles chip.t_wr in
    let power_up = cycles (chip.power_up_us *. 1e3) in
    (* A refresh a little more often than the average the chip needs. *)
    let refresh_interval =
      cycles
        (chip.refresh_period_ms *. 1e6 /. Int.to_float chip.refresh_rows *. refresh_margin)
    in
    let counter_bits = num_bits_to_represent (Int.max power_up refresh_interval) in
    (* Registered pins *)
    let command = Always.Variable.reg spec ~width:4 in
    let addr = Always.Variable.reg spec ~width:addr_bits in
    let ba = Always.Variable.reg spec ~width:Config.bank_bits in
    let dqm =
      Always.Variable.reg (Reg_spec.override spec ~clear_to:(ones bytes)) ~width:bytes
    in
    let dq_out = Always.Variable.reg spec ~width:Config.data_bits in
    let dq_oe = Always.Variable.reg spec ~width:Config.data_bits in
    let cke = Always.Variable.reg spec ~width:1 in
    (* The controller *)
    let wait = Always.Variable.reg spec ~width:counter_bits in
    let refreshes_left = Always.Variable.reg spec ~width:8 in
    let since_refresh = Always.Variable.reg spec ~width:counter_bits in
    let refresh_due = since_refresh.value >=:. refresh_interval in
    let latched = Request.Of_always.reg spec in
    let issue_read = Always.Variable.wire ~default:gnd in
    let module State = struct
      type t =
        | Power_up
        | Precharge_all
        | Init_refresh
        | Load_mode
        | Idle
        | Refresh
        | Access
        | Precharge
        | Recover
      [@@deriving sexp_of, compare, enumerate]
    end
    in
    let state = Always.State_machine.create (module State) spec in
    let send c = Always.(command <-- of_int ~width:4 (Command.pins c)) in
    let nop = send Command.Nop in
    let open Always in
    let bank_of address = sel_bottom (srl address Config.column_bits) Config.bank_bits in
    let row_of address = drop_bottom address (Config.column_bits + Config.bank_bits) in
    let column_of address = sel_bottom address Config.column_bits in
    let go next ~after = [ wait <--. after - 1; state.set_next next ] in
    let mode_register =
      (* Burst length 1, sequential, the CAS latency, and single writes. *)
      of_int ~width:addr_bits ((Config.cas_latency lsl 4) lor (1 lsl 9))
    in
    compile
      [ (* Every cycle sends a NOP and stops driving the data pins, unless the state says
           otherwise. *)
        nop
      ; dq_oe <--. 0
      ; since_refresh <-- since_refresh.value +:. 1
      ; state.switch
          [ ( Power_up
            , [ cke <-- vdd
              ; dqm <-- ones bytes
              ; if_
                  (wait.value ==:. power_up)
                  [ wait <--. 0; state.set_next Precharge_all ]
                  [ wait <-- wait.value +:. 1 ]
              ] )
          ; ( Precharge_all
            , [ send Precharge
              ; addr <-- of_int ~width:addr_bits (1 lsl 10)
              ; refreshes_left <--. chip.power_up_refreshes
              ]
              @ go Init_refresh ~after:t_rp )
          ; ( Init_refresh
            , [ if_
                  (wait.value ==:. 0)
                  [ if_
                      (refreshes_left.value ==:. 0)
                      [ send Load_mode
                      ; addr <-- mode_register
                      ; ba <--. 0
                      ; wait <--. t_mrd - 1
                      ; state.set_next Load_mode
                      ]
                      [ send Refresh
                      ; refreshes_left <-- refreshes_left.value -:. 1
                      ; wait <--. t_rc - 1
                      ; since_refresh <--. 0
                      ]
                  ]
                  [ wait <-- wait.value -:. 1 ]
              ] )
          ; ( Load_mode
            , [ if_
                  (wait.value ==:. 0)
                  [ dqm <--. 0; state.set_next Idle ]
                  [ wait <-- wait.value -:. 1 ]
              ] )
          ; ( Idle
            , [ if_
                  refresh_due
                  ([ send Refresh; since_refresh <--. 0 ] @ go Refresh ~after:t_rc)
                  [ when_
                      request.valid
                      ([ Request.Of_always.assign latched request
                       ; send Active
                       ; ba <-- bank_of request.address
                       ; addr <-- uresize (row_of request.address) addr_bits
                       ]
                       @ go Access ~after:t_rcd)
                  ]
              ] )
          ; ( Refresh
            , [ if_
                  (wait.value ==:. 0)
                  [ state.set_next Idle ]
                  [ wait <-- wait.value -:. 1 ]
              ] )
          ; ( Access
            , [ if_
                  (wait.value ==:. 0)
                  ([ addr <-- uresize (column_of latched.address.value) addr_bits
                   ; if_
                       latched.write.value
                       [ send Write
                       ; dq_out <-- latched.writedata.value
                       ; dq_oe <-- ones Config.data_bits
                       ; dqm <-- ~:(latched.byteenable.value)
                       ]
                       [ send Read; dqm <--. 0; issue_read <-- vdd ]
                   ]
                   (* PRECHARGE waits for the row's minimum active time, counted from
                      ACTIVE, and after a write for the write recovery time too. *)
                   @ go Precharge ~after:(Int.max (t_ras - t_rcd) (t_wr + 1)))
                  [ wait <-- wait.value -:. 1 ]
              ] )
          ; ( Precharge
            , [ if_
                  (wait.value ==:. 0)
                  ([ send Precharge; addr <--. 0; dqm <--. 0 ]
                   (* The next ACTIVE waits for the precharge and for the bank's
                      ACTIVE-to-ACTIVE time counted from this access's ACTIVE. *)
                   @ go
                       Recover
                       ~after:(Int.max t_rp (t_rc - Int.max t_ras (t_rcd + t_wr + 1))))
                  [ wait <-- wait.value -:. 1 ]
              ] )
          ; ( Recover
            , [ if_
                  (wait.value ==:. 0)
                  [ state.set_next Idle ]
                  [ wait <-- wait.value -:. 1 ]
              ] )
          ]
      ];
    (* Read data reaches the input register on the clock edge [cas_latency] cycles after
       the chip takes the READ, which is one edge after the command register holds it. The
       register has no clear, so it fits in the data pins' I/O cells. *)
    let captured = reg (Reg_spec.create () ~clock:domain.clock) dq.dq in
    let readdatavalid = pipeline spec ~n:(Config.cas_latency + 2) issue_read.value in
    let pin_of_command n = Signal.bit command.value n in
    ( { Response.readdata = captured
      ; readdatavalid
      ; ready = state.is Idle &: ~:refresh_due
      }
    , { O.addr = addr.value
      ; ba = ba.value
      ; cas_n = pin_of_command 1
      ; cke = cke.value
      ; clk = clocks.chip_clock
      ; cs_n = pin_of_command 3
      ; dq = dq_out.value
      ; dq_oe = dq_oe.value
      ; dqm = dqm.value
      ; ras_n = pin_of_command 2
      ; we_n = pin_of_command 0
      } )
  ;;

  (* The speed grade is the last digit of an ordering code, e.g., 7 in 10M50DAF484C7G. *)
  let speed_grade part =
    match String.rfindi part ~f:(fun _ c -> Char.is_digit c) with
    | Some i -> String.of_char part.[i]
    | None ->
      raise_s [%message "Cannot read a speed grade from this part" (part : string)]
  ;;

  module Intel = struct
    let entity = "sdram_controller"
    let instance_name = "sdram_ip"
    let core_port name = "sdram_ip_" ^ name

    (* A Platform Designer system holding a clock source and an
       altera_avalon_new_sdram_controller, with the clock, reset, [s1] slave and the [wire]
       conduit exported. Every timing parameter comes from [Config.chip]. *)
    let qsys ~family ~part ~clock_hz =
      let chip = Config.chip in
      let family = Family.to_string family in
      let speed_grade = speed_grade part in
      let float f = Printf.sprintf "%.3f" f in
      let tmrd = cycles ~clock_hz chip.t_mrd in
      let refresh_us =
        chip.refresh_period_ms *. 1e3 /. Int.to_float chip.refresh_rows *. refresh_margin
      in
      [%string
        {|<?xml version="1.0" encoding="UTF-8"?>
<system name="$${FILENAME}">
 <component name="$${FILENAME}" displayName="$${FILENAME}" version="1.0" description="" tags="" categories="" />
 <parameter name="device" value="%{part}" />
 <parameter name="deviceFamily" value="%{family}" />
 <parameter name="deviceSpeedGrade" value="%{speed_grade}" />
 <parameter name="fabricMode" value="QSYS" />
 <parameter name="generateLegacySim" value="false" />
 <parameter name="generationId" value="0" />
 <parameter name="globalResetBus" value="false" />
 <parameter name="hdlLanguage" value="VERILOG" />
 <parameter name="maxAdditionalLatency" value="1" />
 <parameter name="sopcBorderPoints" value="false" />
 <interface name="clk" internal="clk.clk_in" type="clock" dir="end" />
 <interface name="reset" internal="clk.clk_in_reset" type="reset" dir="end" />
 <interface name="s1" internal="sdram.s1" type="avalon" dir="end" />
 <interface name="wire" internal="sdram.wire" type="conduit" dir="end" />
 <module name="clk" kind="clock_source" version="18.1" enabled="1">
  <parameter name="clockFrequency" value="%{clock_hz#Int}" />
  <parameter name="clockFrequencyKnown" value="true" />
  <parameter name="inputClockFrequency" value="0" />
  <parameter name="resetSynchronousEdges" value="DEASSERT" />
 </module>
 <module name="sdram" kind="altera_avalon_new_sdram_controller" version="18.1" enabled="1">
  <parameter name="TAC" value="%{float chip.t_ac}" />
  <parameter name="TMRD" value="%{tmrd#Int}" />
  <parameter name="TRCD" value="%{float chip.t_rcd}" />
  <parameter name="TRFC" value="%{float chip.t_rc}" />
  <parameter name="TRP" value="%{float chip.t_rp}" />
  <parameter name="TWR" value="%{float chip.t_wr}" />
  <parameter name="casLatency" value="%{Config.cas_latency#Int}" />
  <parameter name="clockRate" value="%{clock_hz#Int}" />
  <parameter name="columnWidth" value="%{Config.column_bits#Int}" />
  <parameter name="dataWidth" value="%{Config.data_bits#Int}" />
  <parameter name="generateSimulationModel" value="false" />
  <parameter name="initNOPDelay" value="0.0" />
  <parameter name="initRefreshCommands" value="%{chip.power_up_refreshes#Int}" />
  <parameter name="masteredTristateBridgeSlave" value="0" />
  <parameter name="model">custom</parameter>
  <parameter name="numberOfBanks" value="%{(1 lsl Config.bank_bits)#Int}" />
  <parameter name="numberOfChipSelects" value="1" />
  <parameter name="pinsSharedViaTriState" value="false" />
  <parameter name="powerUpDelay" value="%{float chip.power_up_us}" />
  <parameter name="refreshPeriod" value="%{float refresh_us}" />
  <parameter name="registerDataIn" value="true" />
  <parameter name="rowWidth" value="%{Config.row_bits#Int}" />
 </module>
 <connection kind="clock" version="18.1" start="clk.clk" end="sdram.clk" />
 <connection kind="reset" version="18.1" start="clk.clk_reset" end="sdram.reset" />
 <interconnectRequirement for="$system" name="qsys_mm.clockCrossingAdapter" value="HANDSHAKE" />
 <interconnectRequirement for="$system" name="qsys_mm.maxAdditionalLatency" value="1" />
</system>
|}]
    ;;

    let wrapper_instance =
      let core name = Wrapper_instance.Core (core_port name) in
      { Wrapper_instance.module_name = entity
      ; instance_name
      ; ports =
          [ "clk_clk", core "clk"
          ; "reset_reset_n", core "reset_n"
          ; "s1_address", core "address"
          ; "s1_byteenable_n", core "byteenable_n"
          ; "s1_chipselect", core "chipselect"
          ; "s1_writedata", core "writedata"
          ; "s1_read_n", core "read_n"
          ; "s1_write_n", core "write_n"
          ; "s1_readdata", core "readdata"
          ; "s1_readdatavalid", core "readdatavalid"
          ; "s1_waitrequest", core "waitrequest"
          ; "wire_addr", Pins_output "dram_addr"
          ; "wire_ba", Pins_output "dram_ba"
          ; "wire_cas_n", Pins_output "dram_cas_n"
          ; "wire_cke", Pins_output "dram_cke"
          ; "wire_cs_n", Pins_output "dram_cs_n"
          ; "wire_dq", Pins_inout "dram_dq"
          ; "wire_dqm", Pins_output "dram_dqm"
          ; "wire_ras_n", Pins_output "dram_ras_n"
          ; "wire_we_n", Pins_output "dram_we_n"
          ]
      }
    ;;

    let message_policy =
      Message_policy.create
        [ Message_policy.allow
            10037
            ~because:
              "conditional expressions that evaluate to a constant, inside Intel's \
               generated SDRAM controller"
        ; Message_policy.allow
            171167
            ~because:"the I/O register placements under 176250 that the fitter ignores"
        ; Message_policy.allow
            176250
            ~because:
              "the IP's read register and its CKE and byte mask outputs have logic \
               beside them, so the fitter keeps them out of the I/O cells. The timing \
               report still checks every SDRAM pin against the chip's clock"
        ; Message_policy.allow
            176251
            ~because:"the same placements, for the bits of the byte mask bus"
        ]
    ;;

    let create ~family ~device scope (clocks : Clock.t) (request : Signal.t Request.t) ~dq
      =
      if Scope.flatten_design scope
      then create clocks request ~dq
      else
        let open Signal in
        Request.iter2 request Request.port_widths ~f:(fun signal expected ->
          if width signal <> expected
          then
            raise_s
              [%message
                "An SDRAM request has the wrong widths"
                  ~request:(Request.map request ~f:width : int Request.t)
                  ~expected:(Request.port_widths : int Request.t)]);
        let domain = clocks.domain in
        constraints clocks;
        Build_inputs.contribute
          (Build_inputs.combine
             (External_rtl.Source.to_build_inputs
                (External_rtl.Source.generated
                   ~name:(entity ^ ".qsys")
                   ~contents:
                     (qsys ~family ~part:device ~clock_hz:domain.spec.frequency_hz)))
             (Build_inputs.wrapper_instance wrapper_instance));
        let output name signal = Core_port.output (core_port name) signal in
        let input name width = Core_port.input (core_port name) width in
        let reading = request.valid &: ~:(request.write) in
        let writing = request.valid &: request.write in
        output "clk" domain.clock;
        output "reset_n" ~:(domain.clear);
        output "address" request.address;
        output "byteenable_n" ~:(request.byteenable);
        output "chipselect" request.valid;
        output "writedata" request.writedata;
        output "read_n" ~:reading;
        output "write_n" ~:writing;
        let readdata = input "readdata" Config.data_bits in
        let readdatavalid = input "readdatavalid" 1 in
        let waitrequest = input "waitrequest" 1 in
        (* The wrapper connects the pins the IP drives to the IP. These ports stay on the
           core, unconnected, except the chip's clock, which the IP does not drive. *)
        ( { Response.readdata; readdatavalid; ready = ~:waitrequest }
        , { (O.map O.port_widths ~f:zero) with clk = clocks.chip_clock } )
    ;;
  end

  module Model = struct
    type bank =
      { mutable open_row : int option
      ; mutable activated : int (* the cycle of the last ACTIVE *)
      ; mutable precharged : int (* the cycle of the last PRECHARGE *)
      ; mutable written : int (* the cycle of the last WRITE *)
      }

    type t =
      { clock_hz : int
      ; chip : Chip.t
      ; mutable cycle : int
      ; mutable cke_since : int option
      ; mutable precharged_all : bool
      ; mutable init_refreshes : int
      ; mutable mode_set : bool
      ; mutable last_refresh : int option
      ; mutable last_mode : int
      ; banks : bank array
      ; memory : (int, int) Hashtbl.t
      ; reads : (int * int) Queue.t (* the cycle to drive and the data *)
      ; mutable last_driven : int
      ; counts : (string, int) Hashtbl.t
      }

    let create ?(chip = Config.chip) ~clock_hz () =
      { clock_hz
      ; chip
      ; cycle = 0
      ; cke_since = None
      ; precharged_all = false
      ; init_refreshes = 0
      ; mode_set = false
      ; last_refresh = None
      ; last_mode = Int.min_value / 2
      ; banks =
          Array.init (1 lsl Config.bank_bits) ~f:(fun _ ->
            { open_row = None
            ; activated = Int.min_value / 2
            ; precharged = Int.min_value / 2
            ; written = Int.min_value / 2
            })
      ; memory = Hashtbl.create (module Int)
      ; reads = Queue.create ()
      ; last_driven = 0
      ; counts = Hashtbl.create (module String)
      }
    ;;

    let commands t =
      Hashtbl.to_alist t.counts |> List.sort ~compare:[%compare: string * int]
    ;;

    (* The value a word that was never written reads as. *)
    let unwritten address =
      address * 0x9E3779B1 lxor (address lsr 7) land ((1 lsl Config.data_bits) - 1)
    ;;

    let model t (o : Bits.t ref O.t) (i : Bits.t ref I.t) =
      let cycles ns = cycles ~clock_hz:t.clock_hz ns in
      let chip = t.chip in
      let now = t.cycle in
      t.cycle <- t.cycle + 1;
      let fail rule details =
        raise_s
          [%message
            "The SDRAM model saw a command the chip does not allow"
              (rule : string)
              ~cycle:(now : int)
              (details : Sexp.t)]
      in
      let at_least ~rule ~since ns =
        if now - since < cycles ns
        then fail rule [%message "" ~cycles:(now - since : int) ~needs:(cycles ns : int)]
      in
      let bit field = Bits.to_bool !field in
      (* Read data drives the pins on the cycle the controller's input register takes it,
         and on no other. Every other cycle the pins carry the complement of the last word
         driven, so a capture a cycle early or late reads a wrong value. *)
      (match Queue.peek t.reads with
       | Some (due, data) when due = now ->
         ignore (Queue.dequeue_exn t.reads : int * int);
         if Bits.to_int !(o.dq_oe) <> 0
         then
           fail
             "the chip and the FPGA both drive the data pins"
             [%message "" ~dq_oe:(Bits.to_bstr !(o.dq_oe) : string)];
         t.last_driven <- data;
         i.dq := Bits.of_int ~width:Config.data_bits data
       | _ ->
         i.dq
         := Bits.of_int
              ~width:Config.data_bits
              (lnot t.last_driven land ((1 lsl Config.data_bits) - 1)));
      (* The chip allows up to 8 postponed refreshes, so at most 9 average periods between
         two. Once the mode register is set this is checked on every cycle, so a controller
         that stops refreshing fails when the limit passes. *)
      Option.iter t.last_refresh ~f:(fun since ->
        let limit =
          cycles (9. *. chip.refresh_period_ms *. 1e6 /. Int.to_float chip.refresh_rows)
        in
        if t.mode_set && now - since > limit
        then
          fail
            "refresh too late"
            [%message "" ~cycles_since_last:(now - since : int) ~(limit : int)]);
      if not (bit o.cke)
      then t.cke_since <- None
      else (
        if Option.is_none t.cke_since then t.cke_since <- Some now;
        let command =
          Command.of_pins
            ~cs_n:(bit o.cs_n)
            ~ras_n:(bit o.ras_n)
            ~cas_n:(bit o.cas_n)
            ~we_n:(bit o.we_n)
          |> function
          | Some command -> command
          | None ->
            fail
              "a command the controller does not send"
              [%message
                ""
                  ~cs_n:(bit o.cs_n : bool)
                  ~ras_n:(bit o.ras_n : bool)
                  ~cas_n:(bit o.cas_n : bool)
                  ~we_n:(bit o.we_n : bool)]
        in
        Hashtbl.update t.counts (Command.name command) ~f:(fun n ->
          1 + Option.value n ~default:0);
        let bank = Bits.to_int !(o.ba) in
        let addr = Bits.to_int !(o.addr) in
        let initialised = t.mode_set in
        (match command with
         | Nop -> ()
         | _ ->
           let since = Option.value_exn t.cke_since in
           at_least ~rule:"power-up wait" ~since (chip.power_up_us *. 1e3);
           at_least ~rule:"tMRD" ~since:t.last_mode chip.t_mrd);
        match command with
        | Nop -> ()
        | Precharge ->
          let all = addr land (1 lsl 10) <> 0 in
          let banks = if all then Array.to_list t.banks else [ t.banks.(bank) ] in
          List.iter banks ~f:(fun b ->
            if Option.is_some b.open_row
            then (
              at_least ~rule:"tRAS" ~since:b.activated chip.t_ras;
              at_least ~rule:"tWR" ~since:b.written chip.t_wr);
            b.open_row <- None;
            b.precharged <- now);
          if all then t.precharged_all <- true
        | Refresh ->
          if not t.precharged_all then fail "REFRESH before PRECHARGE ALL" [%message ""];
          Array.iter t.banks ~f:(fun b ->
            if Option.is_some b.open_row then fail "REFRESH with a row open" [%message ""];
            at_least ~rule:"tRP" ~since:b.precharged chip.t_rp);
          Option.iter t.last_refresh ~f:(fun since ->
            at_least ~rule:"tRC between refreshes" ~since chip.t_rc);
          Array.iter t.banks ~f:(fun b -> b.activated <- now);
          t.last_refresh <- Some now;
          if not initialised then t.init_refreshes <- t.init_refreshes + 1
        | Load_mode ->
          if t.init_refreshes < chip.power_up_refreshes
          then
            fail
              "LOAD MODE REGISTER before the power-up refreshes"
              [%message "" ~refreshes:(t.init_refreshes : int)];
          Array.iter t.banks ~f:(fun b ->
            if Option.is_some b.open_row
            then fail "LOAD MODE with a row open" [%message ""]);
          let cas = (addr lsr 4) land 0b111 in
          if addr land 0b111 <> 0 || cas <> Config.cas_latency
          then
            fail
              "the mode register is not burst length 1 at this CAS latency"
              [%message "" ~mode:(addr : int)];
          t.mode_set <- true;
          t.last_mode <- now
        | Active ->
          if not initialised
          then fail "ACTIVE before the mode register is set" [%message ""];
          let b = t.banks.(bank) in
          if Option.is_some b.open_row then fail "ACTIVE on an open bank" [%message ""];
          at_least ~rule:"tRP" ~since:b.precharged chip.t_rp;
          at_least ~rule:"tRC" ~since:b.activated chip.t_rc;
          b.open_row <- Some addr;
          b.activated <- now
        | Read | Write ->
          let b = t.banks.(bank) in
          (match b.open_row with
           | None -> fail "READ or WRITE on a closed bank" [%message (bank : int)]
           | Some row ->
             at_least ~rule:"tRCD" ~since:b.activated chip.t_rcd;
             let column = addr land ((1 lsl Config.column_bits) - 1) in
             let address =
               (((row lsl Config.bank_bits) lor bank) lsl Config.column_bits) lor column
             in
             let dqm = Bits.to_int !(o.dqm) in
             (match command with
              | Write ->
                if Bits.to_int !(o.dq_oe) <> (1 lsl Config.data_bits) - 1
                then fail "WRITE without driving every data pin" [%message ""];
                let data = Bits.to_int !(o.dq) in
                let old =
                  Hashtbl.find t.memory address
                  |> Option.value ~default:(unwritten address)
                in
                let merged =
                  List.fold (List.range 0 bytes) ~init:old ~f:(fun word byte ->
                    if dqm land (1 lsl byte) <> 0
                    then word
                    else (
                      let mask = 0xff lsl (8 * byte) in
                      word land lnot mask lor (data land mask)))
                in
                Hashtbl.set t.memory ~key:address ~data:merged;
                b.written <- now
              | _ ->
                if dqm <> 0 then fail "READ with byte masks set" [%message ""];
                let data =
                  Hashtbl.find t.memory address
                  |> Option.value ~default:(unwritten address)
                in
                Queue.enqueue t.reads (now + Config.cas_latency, data))))
    ;;
  end
end
