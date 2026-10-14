open! Core
open Hardcaml
open Quartzite

module Bus = Avalon.Mm.Make (struct
    let address_bits = 3
    let data_bits = 32
    let burst_bits = 1
  end)

module Master = Avalon.Sim_master (Bus)
module Step = Master.Step
module Registers = Avalon.Register_file.Make (Bus)

module I = struct
  type 'a t =
    { clock : 'a
    ; clear : 'a
    ; stall : 'a
    ; switches : 'a [@bits 10]
    ; bus : 'a Bus.Master_to_slave.t [@rtlprefix "m_"]
    }
  [@@deriving hardcaml]
end

module O = struct
  type 'a t =
    { bus : 'a Bus.Slave_to_master.t [@rtlprefix "s_"]
    ; leds : 'a [@bits 10]
    ; control : 'a [@bits 16]
    }
  [@@deriving hardcaml]
end

let registers ~switches =
  [ { Avalon.Register_file.name = "leds"; width = 10; access = `Read_write Fn.id }
  ; { name = "switches"; width = 10; access = `Read_only switches }
  ; { name = "control"; width = 16; access = `Write_only }
  ; { name = "id"; width = 32; access = `Read_only (Signal.of_int ~width:32 0xC0FFEE) }
  ]
;;

let create ~read_latency (i : _ I.t) =
  let s2m, written =
    Registers.create
      ~read_latency
      ~stall:i.stall
      ~clock:i.clock
      ~clear:i.clear
      ~registers:(registers ~switches:i.switches)
      i.bus
  in
  match written with
  | [ leds; _switches; control; _id ] -> { O.bus = s2m; leds; control }
  | _ -> assert false
;;

let address name =
  Avalon.Register_file.address (registers ~switches:(Signal.zero 10)) name
;;

let print_raise f =
  match f () with
  | (_ : _) -> print_endline "no error raised"
  | exception exn -> print_s [%sexp (exn : exn)]
;;

module Sim = Cyclesim.With_interface (I) (O)

(* Runs [testbench] against a register file. [stall] gives the stall input for a cycle
   number so a test can inject [waitrequest]. Returns the testbench's result and the
   number of cycles it took. *)
let simulate ?(read_latency = 1) ?(stall = Fn.const false) testbench =
  let sim = Sim.create (create ~read_latency) in
  let inputs = Cyclesim.inputs sim in
  let outputs = Cyclesim.outputs ~clock_edge:Before sim in
  inputs.switches := Bits.of_int ~width:10 0b1010101010;
  let master =
    Master.create ~master_to_slave:inputs.bus ~slave_to_master:outputs.bus ()
  in
  let cycles = ref 0 in
  let result =
    Step.run_until_finished () ~simulator:sim ~testbench:(fun () ->
      let open Step.Let_syntax in
      let%bind (_ : _ Step.finished_event) =
        Step.spawn (fun () ->
          let rec loop () =
            inputs.stall := Bits.of_bool (stall !cycles);
            let%bind () = Step.cycle () in
            Int.incr cycles;
            loop ()
          in
          loop ())
      in
      testbench master outputs)
  in
  result, !cycles
;;

(* Stalls on two cycles in every five so commands are held across several cycles at
   different points of the sequence. *)
let stall_pattern cycle = cycle % 5 = 1 || cycle % 5 = 2

let%expect_test "writes and reads round-trip through waitrequest stalls" =
  let (results, leds, control, stalled), _ =
    simulate ~stall:stall_pattern (fun master outputs ->
      let open Step.Let_syntax in
      let%bind () = Master.write master ~address:(address "leds") 0x3FF in
      let%bind () = Master.write master ~address:(address "control") 0xBEEF in
      (* Only the low byte is enabled so the high byte keeps 0xBE. *)
      let%bind () =
        Master.write master ~address:(address "control") ~byteenable:0b0001 0x12
      in
      (* A read-only register ignores writes. *)
      let%bind () = Master.write master ~address:(address "switches") 0 in
      let%bind results =
        Master.run
          master
          (List.map [ 0; 1; 2; 3; 7 ] ~f:(fun address -> Master.Read { address }))
      in
      return
        ( results
        , Bits.to_int !(outputs.leds)
        , Bits.to_int !(outputs.control)
        , Master.stalled_cycles master ))
  in
  print_s
    [%message
      ""
        ~reads:(List.map results ~f:(sprintf "0x%x") : string list)
        ~leds:(sprintf "0x%x" leds : string)
        ~control:(sprintf "0x%x" control : string)
        ~stalls_injected:(stalled > 0 : bool)];
  [%expect
    {|
    ((reads (0x3ff 0x2aa 0x0 0xc0ffee 0x0)) (leds 0x3ff) (control 0xbe12)
     (stalls_injected true))
    |}]
;;

let%expect_test "reads are pipelined: several are outstanding at once" =
  let read_four master =
    Master.run master (List.init 4 ~f:(fun _ -> Master.Read { address = address "id" }))
  in
  let one_latency, short = simulate ~read_latency:1 (fun master _ -> read_four master) in
  let four_latency, long = simulate ~read_latency:4 (fun master _ -> read_four master) in
  print_s
    [%message
      ""
        (one_latency : int list)
        (four_latency : int list)
        ~extra_cycles:(long - short : int)];
  (* Back-to-back reads with three more cycles of latency cost three more cycles in
     total. A fixed-latency master waiting for each answer would cost twelve. *)
  [%expect
    {|
    ((one_latency (12648430 12648430 12648430 12648430))
     (four_latency (12648430 12648430 12648430 12648430)) (extra_cycles 3))
    |}]
;;

let%expect_test "the master times out on a slave that stalls forever" =
  print_raise (fun () ->
    simulate ~stall:(Fn.const true) (fun master _ -> Master.read master ~address:0));
  [%expect
    {|
    ("The Avalon slave did not respond" (cycles 1001)
     (pending_commands ((Read (address 0)))) (reads_returned 0)
     (reads_expected 1))
    |}]
;;

let%expect_test "a register file rejects a bad register list" =
  let clock = Signal.input "clock" 1
  and clear = Signal.input "clear" 1 in
  let bus = Bus.Master_to_slave.Of_signal.inputs () in
  let try_ ?read_latency registers =
    print_raise (fun () -> Registers.create ?read_latency ~clock ~clear ~registers bus)
  in
  let reg ?(width = 8) name =
    { Avalon.Register_file.name; width; access = `Write_only }
  in
  try_ [ reg "a"; reg "a" ];
  try_ [ reg ~width:33 "wide" ];
  try_ (List.init 9 ~f:(fun i -> reg (Int.to_string i)));
  try_ ~read_latency:0 [ reg "a" ];
  try_ [ { name = "status"; width = 8; access = `Read_only (Signal.zero 4) } ];
  [%expect
    {|
    ("Two registers share a name" (name a))
    ("A register's width must be between 1 and the bus width" (name wide)
     (width 33) (data_bits 32))
    ("More registers than the address width can reach" (registers 9)
     (address_bits 3))
    ("A register file's read latency must be at least 1" (read_latency 0))
    ("A read-only register's signal does not match its declared width"
     (name status) (width 8) (signal_width 4))
    |}]
;;
