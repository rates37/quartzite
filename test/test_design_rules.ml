open! Core
open Hardcaml
open Quartzite
module Board = Design.Make (Quartzite_de10_lite.De10_lite)
module User = Board.User_application

let elaborate name create =
  (match Board.Sim.create create with
   | _ -> printf "%s, simulation: elaborated\n" name
   | exception exn -> print_s [%message (name ^ ", simulation") (exn : exn)]);
  match Board.Rtl_generator.generate create (To_buffer (Buffer.create 1024)) with
  | _ -> printf "%s, Verilog: elaborated\n" name
  | exception exn -> print_s [%message (name ^ ", Verilog") (exn : exn)]
;;

let%expect_test "a combinational loop fails before Quartus, naming the signals in it" =
  elaborate "loop" (fun _scope (i : Signal.t User.I.t) ->
    let open Signal in
    let feedback = wire Board.num_leds in
    feedback <== feedback ^: i.switches;
    { User.empty_output with leds = feedback });
  [%expect
    {|
    ("loop, simulation"
     (exn
      ("Combinational loop"
       ((xor (width 10) (arguments (wire wire))) (wire (width 10) (data_in xor))))))
    ("loop, Verilog"
     (exn
      ("Combinational loop"
       ((xor (width 10) (arguments (wire wire))) (wire (width 10) (data_in xor))))))
    |}]
;;

let%expect_test "an unassigned wire fails before Quartus" =
  elaborate "unassigned" (fun _scope (_ : Signal.t User.I.t) ->
    { User.empty_output with leds = Signal.wire Board.num_leds });
  [%expect
    {|
    ("unassigned, simulation"
     (exn
      ("circuit input signal must have a port name (unassigned wire?)"
       (input_signal (wire (width 10) (data_in empty))))))
    ("unassigned, Verilog"
     (exn
      ("circuit input signal must have a port name (unassigned wire?)"
       (input_signal (wire (width 10) (data_in empty))))))
    |}]
;;

let%expect_test "the clock check finds a register clocked by a switch" =
  let circuit, _, _ =
    Board.Rtl_generator.circuit (fun _scope (i : Signal.t User.I.t) ->
      let open Signal in
      let clock = select i.switches 0 0 in
      { User.empty_output with
        leds =
          uresize (reg_fb (Reg_spec.create () ~clock) ~width:1 ~f:( ~: )) Board.num_leds
      })
  in
  Board_tests.check_registers_clocked_by_oscillators
    (module Quartzite_de10_lite.De10_lite)
    circuit;
  [%expect
    {|
    ("A register in the top level is not clocked by an oscillator port"
     (board DE10-Lite))
    |}]
;;

let%expect_test "the resource estimate of the init template's design" =
  print_s
    [%sexp
      (Board.utilization (fun _scope (i : Signal.t User.I.t) ->
         let open Signal in
         let domain = Board.primary_domain i in
         let tick = Board.Utilities.With_domain.strobe_hz ~domain ~hz:1.0 in
         let seconds =
           Board.Utilities.With_domain.free_running_counter
             ~domain
             ~enable:(tick &: ~:(i.buttons.:(0)))
             ~width:8
         in
         { User.empty_output with
           leds = uresize i.switches Board.num_leds
         ; seven_segment =
             Displays.of_alist
               (module Signal)
               ~count:Board.num_seven_segment
               [ 0, Seven_segment.display_hex ~digits:2 seconds ]
         })
       : Circuit_utilization.t)];
  [%expect
    {|
    ((name de10_lite_top)
     (adders ((count 3) (total_bits 42) (max_instance_bits 26)))
     (and_gates ((count 1) (total_bits 1)))
     (xor_gates ((count 1) (total_bits 2)))
     (not_gates ((count 4) (total_bits 18)))
     (equals ((count 4) (total_bits 4) (max_instance_bits 1)))
     (multiplexers
      ((count 4) (total_bits 292)
       (multiplexers
        (((number_of_data_elements 2) (max_instance_bits 52) (total_bits 68)
          (count 2))
         ((number_of_data_elements 16) (max_instance_bits 112) (total_bits 224)
          (count 2))))))
     (registers ((count 3) (total_bits 42)))
     (constants ((count 76) (total_bits 656)))
     (wires ((count 39) (total_bits 302)))
     (concatenation ((count 2) (total_bits 16)))
     (part_selects ((count 3) (total_bits 9))))
    |}]
;;

let%expect_test "a vendor primitive is named in the estimate but not sized" =
  print_s
    [%sexp
      (Board.utilization (fun scope (i : Signal.t User.I.t) ->
         let contents = Array.init 4 ~f:(fun value -> Bits.of_int ~width:10 value) in
         { User.empty_output with
           leds =
             Board.Memory.rom
               scope
               ~contents
               ~clock:i.clock
               ~address:(Signal.select i.switches 1 0)
         })
       : Circuit_utilization.t)];
  [%expect
    {|
    ((name de10_lite_top) (constants ((count 29) (total_bits 224)))
     (wires ((count 35) (total_bits 266)))
     (part_selects ((count 1) (total_bits 2)))
     (instantiations ((Instantiation altsyncram))))
    |}]
;;
