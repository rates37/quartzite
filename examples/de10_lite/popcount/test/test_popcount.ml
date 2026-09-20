(* test_popcount.ml *)

(* Tests for the popcount example.

   The design's only logic is a Verilog module, so a simulation runs the model supplied
   beside it rather than the file. What these tests check is the wiring on either side of
   it: the switches reaching the module's input, and its count reaching the display and
   the LED bar. That the model agrees with the Verilog is not something a simulation can
   establish, and the board is what settles it. *)

open! Core
open Hardcaml
open Popcount
open Board

let read switches =
  let sim = Sim.create create in
  Sim.release_reset sim;
  Sim.set_switches sim switches;
  Sim.cycles sim 1;
  print_string (Sim.to_ascii sim)
;;

let%expect_test "the count follows the switches" =
  read 0b0000000000;
  read 0b0000000001;
  read 0b1010101010;
  read 0b1111111111;
  [%expect
    {|
    SW    ▼▼▼▼▼▼▼▼▼▼      LEDR  ○○○○○○○○○○
    KEY   [ ] [ ]         HEX   [ ][ ][ ][ ][ ][0]
    SW    ▼▼▼▼▼▼▼▼▼▲      LEDR  ○○○○○○○○○●
    KEY   [ ] [ ]         HEX   [ ][ ][ ][ ][ ][1]
    SW    ▲▼▲▼▲▼▲▼▲▼      LEDR  ○○○○○●●●●●
    KEY   [ ] [ ]         HEX   [ ][ ][ ][ ][ ][5]
    SW    ▲▲▲▲▲▲▲▲▲▲      LEDR  ●●●●●●●●●●
    KEY   [ ] [ ]         HEX   [ ][ ][ ][ ][ ][A]
    |}]
;;

(* The Verilog is what is compiled, so the .v has to be in the project. The design
   contributes it while it elaborates, which is the half that is easy to forget when the
   instantiation and the assignment are written separately. *)
let%expect_test "the design contributes its Verilog to the project" =
  let _circuit, _scope, build_inputs = Rtl_generator.circuit create in
  List.iter (Build_inputs.assignments build_inputs) ~f:(fun (name, value) ->
    print_endline (Build_inputs.qsf_line ~name ~value));
  List.iter (Build_inputs.files_to_copy build_inputs) ~f:(fun (name, source) ->
    printf "copy %s from %s\n" name source);
  [%expect
    {|
    set_global_assignment -name VERILOG_FILE popcount.v
    copy popcount.v from examples/de10_lite/popcount/popcount.v
    |}]
;;

(* Without a model there is nothing for Cyclesim to run, and the message says which
   module is missing one. *)
let%expect_test "simulating without a model" =
  let no_model scope (i : Signal.t I.t) =
    let { Ports.O.count } =
      Verilog_popcount.create
        ~parameters:[ Parameter.create ~name:"WIDTH" ~value:(Int num_switches) ]
        scope
        { Ports.I.data = i.switches }
    in
    { empty_output with leds = Signal.uresize count num_leds }
  in
  (match Sim.create no_model with
   | (_ : Sim.t) -> print_endline "no exception"
   | exception exn -> print_s [%sexp (exn : exn)]);
  [%expect
    {|
    ("This external RTL module has no simulation model" (entity popcount)
     (hint
      "Cyclesim cannot read the source file, so pass [~simulation_model] to describe the module in Hardcaml, or build the design in a scope that does not flatten"))
    |}]
;;
