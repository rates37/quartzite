open! Core
open Hardcaml
open Signal

let fifo_depth = 64
let default_drop_after = Time_ns.Span.of_int_ms 200
let entity = "jtag_uart_system"

module O = struct
  type 'a t =
    { rx : 'a With_valid.t
    ; tx_ready : 'a
    }
end

module Slave = struct
  module I = struct
    type 'a t =
      { chipselect : 'a
      ; address : 'a
      ; read_n : 'a
      ; write_n : 'a
      ; writedata : 'a [@bits 32]
      }
    [@@deriving hardcaml]
  end

  module O = struct
    type 'a t =
      { readdata : 'a [@bits 32]
      ; waitrequest : 'a
      }
    [@@deriving hardcaml]
  end
end

(* The data register: the byte in 7:0, RVALID in 15. The control register: the free
   space in the send FIFO in 31:16. *)
let rvalid_bit = 15
let write_space readdata = readdata.:[31, 16]

(* The speed grade is the last digit of an ordering code: 7 in 10M50DAF484C7G and in
   EP4CE115F29C7. *)
let speed_grade device =
  match String.rfindi device ~f:(fun _ c -> Char.is_digit c) with
  | Some i -> String.of_char device.[i]
  | None ->
    raise_s
      [%message
        "Cannot read a speed grade from this device name"
          (device : string)
          ~hint:"pass the full ordering code, e.g., 10M50DAF484C7G"]
;;

(* Saved by qsys-script from a system holding a clock source and an
   altera_avalon_jtag_uart, with the UART's Avalon-MM slave, and the clock and reset
   inputs, exported. Its interrupt is not exported because the state machine polls. *)
let qsys ~family ~device ~clock_hz =
  let family = Family.to_string family in
  let speed_grade = speed_grade device in
  [%string
    {|<?xml version="1.0" encoding="UTF-8"?>
<system name="$${FILENAME}">
 <component name="$${FILENAME}" displayName="$${FILENAME}" version="1.0" description="" tags="" categories="" />
 <parameter name="clockCrossingAdapter" value="HANDSHAKE" />
 <parameter name="device" value="%{device}" />
 <parameter name="deviceFamily" value="%{family}" />
 <parameter name="deviceSpeedGrade" value="%{speed_grade}" />
 <parameter name="fabricMode" value="QSYS" />
 <parameter name="generateLegacySim" value="false" />
 <parameter name="generationId" value="0" />
 <parameter name="globalResetBus" value="false" />
 <parameter name="hdlLanguage" value="VERILOG" />
 <parameter name="hideFromIPCatalog" value="false" />
 <parameter name="lockedInterfaceDefinition" value="" />
 <parameter name="maxAdditionalLatency" value="1" />
 <parameter name="projectName" value="" />
 <parameter name="sopcBorderPoints" value="false" />
 <parameter name="systemHash" value="0" />
 <parameter name="testBenchDutName" value="" />
 <parameter name="timeStamp" value="0" />
 <parameter name="useTestBenchNamingPattern" value="false" />
 <instanceScript></instanceScript>
 <interface name="clk" internal="clk.clk_in" type="clock" dir="end" />
 <interface name="reset" internal="clk.clk_in_reset" type="reset" dir="end" />
 <interface name="uart" internal="uart.avalon_jtag_slave" type="avalon" dir="end" />
 <module name="clk" kind="clock_source" version="18.1" enabled="1">
  <parameter name="clockFrequency" value="%{clock_hz#Int}" />
  <parameter name="clockFrequencyKnown" value="true" />
  <parameter name="inputClockFrequency" value="0" />
  <parameter name="resetSynchronousEdges" value="DEASSERT" />
 </module>
 <module name="uart" kind="altera_avalon_jtag_uart" version="18.1" enabled="1">
  <parameter name="allowMultipleConnections" value="false" />
  <parameter name="avalonSpec" value="2.0" />
  <parameter name="clkFreq" value="%{clock_hz#Int}" />
  <parameter name="hubInstanceID" value="0" />
  <parameter name="readBufferDepth" value="%{fifo_depth#Int}" />
  <parameter name="readIRQThreshold" value="8" />
  <parameter name="simInputCharacterStream" value="" />
  <parameter name="simInteractiveOptions">NO_INTERACTIVE_WINDOWS</parameter>
  <parameter name="useRegistersForReadBuffer" value="false" />
  <parameter name="useRegistersForWriteBuffer" value="false" />
  <parameter name="useRelativePathForSimFile" value="false" />
  <parameter name="writeBufferDepth" value="%{fifo_depth#Int}" />
  <parameter name="writeIRQThreshold" value="8" />
 </module>
 <connection kind="clock" version="18.1" start="clk.clk" end="uart.clk" />
 <connection kind="reset" version="18.1" start="clk.clk_reset" end="uart.reset" />
 <interconnectRequirement for="$system" name="qsys_mm.clockCrossingAdapter" value="HANDSHAKE" />
 <interconnectRequirement for="$system" name="qsys_mm.enableEccProtection" value="FALSE" />
 <interconnectRequirement for="$system" name="qsys_mm.insertDefaultSlave" value="FALSE" />
 <interconnectRequirement for="$system" name="qsys_mm.maxAdditionalLatency" value="1" />
</system>
|}]
;;

module State = struct
  type t =
    | Read_data
    | Read_control
    | Write_data
  [@@deriving sexp_of, compare, enumerate]
end

let driver ~drop_after_cycles (domain : Domain.t) ~(tx : Signal.t With_valid.t) ~slave_o =
  let open Always in
  let spec = Domain.reg_spec domain in
  let sm = State_machine.create (module State) spec in
  let { Slave.O.readdata; waitrequest } = slave_o in
  let pending = Variable.reg spec ~width:1 in
  let byte = Variable.reg spec ~width:8 in
  let waited = Variable.reg spec ~width:(Int.ceil_log2 (drop_after_cycles + 2)) in
  let dropping = Variable.reg spec ~width:1 in
  let rx_valid = Variable.reg spec ~width:1 in
  let rx_value = Variable.reg spec ~width:8 in
  let tx_ready = ~:(pending.value) in
  let accepted = tx.valid &: tx_ready in
  let finished = ~:waitrequest in
  let timed_out = waited.value >=:. drop_after_cycles in
  compile
    [ rx_valid <-- gnd
    ; when_
        accepted
        [ pending <-- vdd; byte <-- tx.value; waited <-- zero (width waited.value) ]
    ; when_ (pending.value &: ~:timed_out) [ waited <-- waited.value +:. 1 ]
    ; sm.switch
        [ ( Read_data
          , [ when_
                finished
                [ when_
                    readdata.:(rvalid_bit)
                    [ rx_valid <-- vdd; rx_value <-- readdata.:[7, 0] ]
                ; when_ pending.value [ sm.set_next Read_control ]
                ]
            ] )
        ; ( Read_control
          , [ when_
                finished
                [ if_
                    (write_space readdata <>:. 0)
                    [ dropping <-- gnd; sm.set_next Write_data ]
                    [ when_
                        (timed_out |: dropping.value)
                        [ pending <-- gnd; dropping <-- vdd ]
                    ; sm.set_next Read_data
                    ]
                ]
            ] )
        ; Write_data, [ when_ finished [ pending <-- gnd; sm.set_next Read_data ] ]
        ]
    ];
  let o = { O.rx = { valid = rx_valid.value; value = rx_value.value }; tx_ready } in
  let slave_i =
    { Slave.I.chipselect = vdd
    ; address = sm.is Read_control
    ; read_n = ~:(sm.is Read_data |: sm.is Read_control)
    ; write_n = ~:(sm.is Write_data)
    ; writedata = uresize byte.value 32
    }
  in
  o, slave_i
;;

module Model = struct
  type t =
    { slave : Signal.t Slave.O.t
    ; host_rx : Signal.t With_valid.t
    }

  let create (domain : Domain.t) (i : Signal.t Slave.I.t) ~host_tx ~host_rx_ready =
    let spec = Domain.reg_spec domain in
    let command = i.chipselect &: (~:(i.read_n) |: ~:(i.write_n)) in
    (* High out of reset and low for the second cycle of each command. *)
    let waitrequest = wire 1 in
    waitrequest <== reg (Reg_spec.override spec ~clear_to:vdd) ~:(command &: waitrequest);
    (* The slave acts on the first cycle of a command while waitrequest is high. *)
    let act = command &: waitrequest in
    let data_register = ~:(i.address) in
    let fifo ~write ~data ~read =
      Fifo.create
        ~showahead:true
        ()
        ~capacity:fifo_depth
        ~clock:domain.clock
        ~clear:domain.clear
        ~wr:write
        ~d:data
        ~rd:read
    in
    let receive_read = wire 1 in
    let receive =
      fifo ~write:host_tx.With_valid.valid ~data:host_tx.value ~read:receive_read
    in
    receive_read <== (act &: ~:(i.read_n) &: data_register &: ~:(receive.empty));
    let send_write = wire 1 in
    let send_read = wire 1 in
    let send = fifo ~write:send_write ~data:i.writedata.:[7, 0] ~read:send_read in
    send_write <== (act &: ~:(i.write_n) &: data_register &: ~:(send.full));
    send_read <== (host_rx_ready &: ~:(send.empty));
    let data_word = concat_msb [ zero 16; ~:(receive.empty); zero 7; receive.q ] in
    let space = of_int ~width:(width send.used) fifo_depth -: send.used in
    let control_word = concat_msb [ uresize space 16; zero 16 ] in
    let readdata =
      reg spec ~enable:(act &: ~:(i.read_n)) (mux2 data_register data_word control_word)
    in
    { slave = { readdata; waitrequest }
    ; host_rx = { valid = ~:(send.empty); value = send.q }
    }
  ;;
end

module Ports = struct
  module I = struct
    type 'a t =
      { clk_clk : 'a
      ; reset_reset_n : 'a
      ; uart : 'a Slave.I.t [@rtlprefix "uart_"]
      }
    [@@deriving hardcaml]
  end

  module O = struct
    type 'a t = { uart : 'a Slave.O.t [@rtlprefix "uart_"] } [@@deriving hardcaml]
  end
end

let create ?instance ?(drop_after = default_drop_after) scope ~family ~device domain ~tx =
  let drop_after_cycles = Domain.cycles_of_span_exn domain drop_after in
  let slave_o = Slave.O.Of_signal.wires () in
  let o, slave_i = driver ~drop_after_cycles domain ~tx ~slave_o in
  let module Instance = External_rtl.Make (struct
      let entity = entity

      let sources =
        [ External_rtl.Source.generated
            ~name:(entity ^ ".qsys")
            ~contents:(qsys ~family ~device ~clock_hz:domain.spec.frequency_hz)
        ]
      ;;

      module I = Ports.I
      module O = Ports.O
    end)
  in
  Build_inputs.contribute (Build_inputs.sdc Sdc.jtag_pin_false_paths);
  let { Ports.O.uart } =
    Instance.create
      ~instance:(Option.value instance ~default:"jtag_uart")
      ~simulation_model:(fun i ->
        let model =
          Model.create
            domain
            i.uart
            ~host_tx:{ valid = gnd; value = zero 8 }
            ~host_rx_ready:gnd
        in
        { Ports.O.uart = model.slave })
      scope
      { Ports.I.clk_clk = domain.clock; reset_reset_n = ~:(domain.clear); uart = slave_i }
  in
  Slave.O.Of_signal.assign slave_o uart;
  o
;;

let puts (domain : Domain.t) ~trigger ~ready string =
  if String.is_empty string
  then raise_s [%message "Jtag_uart.puts needs a non-empty string"];
  let spec = Domain.reg_spec domain in
  let length = String.length string in
  let index_bits = Int.max 1 (Int.ceil_log2 length) in
  let sending = wire 1 in
  let index = wire index_bits in
  let advance = sending &: ready in
  let last = index ==:. length - 1 in
  sending
  <== reg_fb spec ~width:1 ~f:(fun busy ->
    mux2 busy (mux2 (advance &: last) gnd vdd) trigger);
  index
  <== reg_fb spec ~width:index_bits ~f:(fun i ->
    mux2 advance (mux2 last (zero index_bits) (i +:. 1)) i);
  let characters =
    List.init length ~f:(fun k -> of_int ~width:8 (Char.to_int string.[k]))
  in
  let value =
    match characters with
    | [ only ] -> only
    | _ -> mux index characters
  in
  { With_valid.valid = sending; value }
;;

let message_policy =
  Message_policy.create
    [ Message_policy.allow
        12241
        ~because:
          "connectivity warnings on alt_jtag_atlantic's JTAG ports (raw_tck, tdi and the \
           rest), which the IP leaves unconnected and Quartus connects to the JTAG hub"
    ; Message_policy.allow
        12251
        ~because:"the UART's interrupt is not exported, because the state machine polls"
    ; Message_policy.allow
        332049
        ~because:
          "Quartus' default timing script sets false paths on alt_jtag_atlantic \
           registers this build does not have, and ignores them"
    ; Message_policy.allow 332174 ~because:"the filters of the false paths in 332049"
    ]
;;

module Host = struct
  let arguments ?cable ?quit_after () =
    List.filter_opt
      [ Option.map cable ~f:(fun cable -> "--cable=" ^ cable)
      ; Option.map quit_after ~f:(fun seconds -> sprintf "--quit-after=%d" seconds)
      ]
  ;;

  let quit_keys = [ '\003'; '\004' ]

  let of_exit = function
    | Ok () -> Ok ()
    | Error status ->
      Or_error.error_s
        [%message
          "nios2-terminal failed"
            (status : Core_unix.Exit_or_signal.error)
            ~hint:
              "check the board runs a design with a Jtag_uart, and that nothing else has \
               it open"]
  ;;

  let wait_for pid = of_exit (Core_unix.waitpid pid)

  (* Under WSL, nios2-terminal is a Windows program. When started on a terminal it switches
     the terminal to raw mode, so Ctrl-C is sent to the nios2-terminal as a byte instead of a
     signal. So on a terminal this process reads the keys itself, in raw mode, and passes
     them on through a pipe, stopping nios2-terminal on a quit key. *)
  let relay_keys ~prog ~argv =
    let read_end, write_end = Core_unix.pipe () in
    let pid =
      match Core_unix.fork () with
      | `In_the_child ->
        Core_unix.dup2 ~src:read_end ~dst:Core_unix.stdin ();
        Core_unix.close read_end;
        Core_unix.close write_end;
        never_returns (Core_unix.exec ~prog ~argv ())
      | `In_the_parent pid -> pid
    in
    Core_unix.close read_end;
    let saved = Core_unix.Terminal_io.tcgetattr Core_unix.stdin in
    let raw = { saved with c_icanon = false; c_echo = false; c_isig = false } in
    raw.c_vmin <- 1;
    raw.c_vtime <- 0;
    Core_unix.Terminal_io.tcsetattr raw ~mode:TCSANOW Core_unix.stdin;
    (* nios2-terminal can exit between [wait_nohang] and a write to its pipe. Without
       this, the write raises SIGPIPE, which kills this process before [Exn.protect]
       restores the terminal. With it, the write fails with EPIPE, and the next
       [wait_nohang] returns the exit status. *)
    let saved_sigpipe = Core.Signal.Expert.signal Core.Signal.pipe `Ignore in
    let pass_on keys ~len =
      try ignore (Core_unix.write_substring write_end ~buf:keys ~pos:0 ~len : int) with
      | Core_unix.Unix_error (EPIPE, _, _) -> ()
    in
    let buffer = Bytes.create 64 in
    let rec loop () =
      match Core_unix.wait_nohang (`Pid pid) with
      | Some (_, result) -> Some result
      | None ->
        (match
           Core_unix.select
             ~read:[ Core_unix.stdin ]
             ~write:[]
             ~except:[]
             ~timeout:(`After (Time_ns.Span.of_int_ms 200))
             ()
         with
         | { read = []; _ } -> loop ()
         | _ ->
           let count = Core_unix.read Core_unix.stdin ~buf:buffer in
           let keys = Bytes.To_string.sub buffer ~pos:0 ~len:count in
           let quit_at =
             (* End of file, e.g., the terminal closed, quits like a quit key. Without
                this, [select] reports stdin readable on every pass and the loop spins. *)
             if count = 0
             then Some 0
             else
               String.lfindi keys ~f:(fun _ c -> List.mem quit_keys c ~equal:Char.equal)
           in
           (match quit_at with
            | Some position ->
              if position > 0 then pass_on keys ~len:position;
              Signal_unix.send_i Core.Signal.term (`Pid pid);
              None
            | None ->
              pass_on keys ~len:count;
              loop ()))
    in
    let finished =
      Exn.protect ~f:loop ~finally:(fun () ->
        (* A terminal that has hung up, e.g., its window closed, fails with EIO and has
           no settings left to restore. *)
        (try Core_unix.Terminal_io.tcsetattr saved ~mode:TCSANOW Core_unix.stdin with
         | Core_unix.Unix_error (EIO, _, _) -> ());
        Core_unix.close write_end;
        Core.Signal.Expert.set Core.Signal.pipe saved_sigpipe)
    in
    match finished with
    | Some result -> of_exit result
    | None ->
      (* nios2-terminal was stopped so ignore its exit status. *)
      ignore (Core_unix.waitpid pid : (unit, Core_unix.Exit_or_signal.error) Result.t);
      Ok ()
  ;;

  let terminal ?cable ?quit_after toolchain () =
    match Toolchain.bin toolchain "nios2-terminal" with
    | exception exn -> Or_error.of_exn exn
    | prog ->
      let argv = prog :: arguments ?cable ?quit_after () in
      if Core_unix.isatty Core_unix.stdin
      then relay_keys ~prog ~argv
      else wait_for (Core_unix.fork_exec ~prog ~argv ())
  ;;
end
