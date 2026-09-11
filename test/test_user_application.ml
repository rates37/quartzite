(* test_user_application.ml *)
open! Core
open Hardcaml
open Quartzite
module De10_lite = Quartzite_de10_lite.De10_lite
module Board = User_application.Make (De10_lite)

let show_ports ports =
  List.iter ports ~f:(fun (name, width) -> printf "%-22s %2d\n" name width)
;;

let%expect_test "the inputs a design sees" =
  show_ports Board.I.(to_list port_names_and_widths);
  [%expect
    {|
    clock                   1
    clear                   1
    clock_clk2              1
    clock_adc               1
    switches               10
    buttons                 2
    |}]
;;

let%expect_test "the outputs a design drives" =
  show_ports Board.O.(to_list port_names_and_widths);
  [%expect
    {|
    leds                   10
    hex_segments0           7
    hex_dp0                 1
    hex_segments1           7
    hex_dp1                 1
    hex_segments2           7
    hex_dp2                 1
    hex_segments3           7
    hex_dp3                 1
    hex_segments4           7
    hex_dp4                 1
    hex_segments5           7
    hex_dp5                 1
    |}]
;;

let%expect_test "an absent peripheral costs nothing" =
  (* None of the DE10-Lite's peripherals are wired up yet, so all of them are
     [Peripheral.None]. Each contributes no ports at all, which is the thing a count of
     zero couldn't do: Hardcaml has no zero-width signal, so [@bits 0] wouldn't
     compile. *)
  printf
    "peripherals: %d input, %d output ports\n"
    (List.length De10_lite.Peripherals.I.(to_list port_names))
    (List.length De10_lite.Peripherals.O.(to_list port_names));
  printf
    "total: %d input ports, %d output ports\n"
    (List.length Board.I.(to_list port_names))
    (List.length Board.O.(to_list port_names));
  [%expect
    {|
    peripherals: 0 input, 0 output ports
    total: 6 input ports, 13 output ports
    |}]
;;

let%expect_test "[empty_output] is sized from the board" =
  printf "leds %d bits\n" (Signal.width Board.empty_output.leds);
  printf "%d displays\n" (List.length Board.empty_output.seven_segment);
  List.iteri Board.empty_output.seven_segment ~f:(fun i display ->
    if i = 0
    then
      printf
        "  each: segments %d bits, dp %d bits\n"
        (Signal.width display.segments)
        (Signal.width display.dp));
  [%expect
    {|
    leds 10 bits
    6 displays
      each: segments 7 bits, dp 1 bits
    |}]
;;

(* This is the whole of what a design has to write. *)
let create _scope (i : Signal.t Board.I.t) = { Board.empty_output with leds = i.switches }

let%expect_test "a design elaborates to RTL" =
  let module Circuit = Circuit.With_interface (Board.I) (Board.O) in
  let scope = Scope.create ~flatten_design:true () in
  let circuit = Circuit.create_exn ~name:"user_application" (create scope) in
  (* Just the port declarations. The body is one wire assignment per output. *)
  Rtl.print Verilog circuit;
  [%expect
    {|
    module user_application (
        switches,
        buttons,
        clear,
        clock,
        clock_adc,
        clock_clk2,
        leds,
        hex_segments0,
        hex_dp0,
        hex_segments1,
        hex_dp1,
        hex_segments2,
        hex_dp2,
        hex_segments3,
        hex_dp3,
        hex_segments4,
        hex_dp4,
        hex_segments5,
        hex_dp5
    );

        input [9:0] switches;
        input [1:0] buttons;
        input clear;
        input clock;
        input clock_adc;
        input clock_clk2;
        output [9:0] leds;
        output [6:0] hex_segments0;
        output hex_dp0;
        output [6:0] hex_segments1;
        output hex_dp1;
        output [6:0] hex_segments2;
        output hex_dp2;
        output [6:0] hex_segments3;
        output hex_dp3;
        output [6:0] hex_segments4;
        output hex_dp4;
        output [6:0] hex_segments5;
        output hex_dp5;

        wire _16;
        wire [6:0] _17;
        wire [9:0] _14;
        assign _16 = 1'b0;
        assign _17 = 7'b0000000;
        assign _14 = switches;
        assign leds = _14;
        assign hex_segments0 = _17;
        assign hex_dp0 = _16;
        assign hex_segments1 = _17;
        assign hex_dp1 = _16;
        assign hex_segments2 = _17;
        assign hex_dp2 = _16;
        assign hex_segments3 = _17;
        assign hex_dp3 = _16;
        assign hex_segments4 = _17;
        assign hex_dp4 = _16;
        assign hex_segments5 = _17;
        assign hex_dp5 = _16;

    endmodule
    |}]
;;

let%expect_test "[hierarchical] gives the design its own module" =
  let scope = Scope.create ~flatten_design:false () in
  let module Circuit = Circuit.With_interface (Board.I) (Board.O) in
  let circuit =
    Circuit.create_exn ~name:"top" (Board.hierarchical ~name:"blinky" create scope)
  in
  let buffer = Buffer.create 4096 in
  Rtl.output
    ~output_mode:(To_buffer buffer)
    ~database:(Scope.circuit_database scope)
    Verilog
    circuit;
  (* Just the structural lines. This checks that [blinky] comes out as its own module
     that [top] instantiates, rather than being inlined into it. *)
  Buffer.contents buffer
  |> String.split_lines
  |> List.filter ~f:(fun line ->
    String.is_prefix (String.strip line) ~prefix:"module "
    || String.is_substring line ~substring:"blinky")
  |> List.iter ~f:(fun line -> print_endline (String.strip line));
  [%expect
    {|
    module blinky (
    module top (
    blinky
    blinky
    |}]
;;
