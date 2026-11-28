open! Core
open Hardcaml
open Popcount
open Board

let read switches =
  let sim = Sim.create create in
  Sim.release_reset sim;
  Sim.set_switches sim switches;
  Sim.cycles sim 1;
  print_string (Sim.to_string sim)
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

let%expect_test "the design contributes its Verilog to the project" =
  let _circuit, _scope, build_inputs = Rtl_generator.circuit create in
  List.iter (Build_inputs.assignments build_inputs) ~f:(fun (name, value) ->
    print_endline (Build_inputs.qsf_line ~name ~value));
  List.iter (Build_inputs.files_to_copy build_inputs) ~f:(fun (name, source) ->
    printf "copy %s from %s\n" name source);
  [%expect
    {|
    set_global_assignment -name VERILOG_FILE popcount.v
    set_global_assignment -name VERILOG_FILE de10_lite_top_pads.v
    copy popcount.v from examples/de10_lite/popcount/popcount.v
    |}]
;;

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
