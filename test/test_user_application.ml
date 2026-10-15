open! Core
open Hardcaml
open Quartzite
module De10_lite = Quartzite_de10_lite.De10_lite
module Board = User_application.Make (De10_lite)

let show_ports ports =
  List.iter ports ~f:(fun (name, width) -> printf "%-22s %2d\n" name width)
;;

let%expect_test "the inputs a design receives" =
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

let create _scope (i : Signal.t Board.I.t) = { Board.empty_output with leds = i.switches }

let%expect_test "a design elaborates to RTL" =
  let module Circuit = Circuit.With_interface (Board.I) (Board.O) in
  let scope = Scope.create ~flatten_design:true () in
  let circuit = Circuit.create_exn ~name:"user_application" (create scope) in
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

(* A board with three output parts laid out flat as per [Peripheral]: one field per part,
   each with its own prefix. Neither has pins because the board is only simulated. *)
module Three_parts = struct
  module Gpio = struct
    type 'a t = { data : 'a [@bits 4] } [@@deriving hardcaml]
  end

  module Vga = struct
    type 'a t =
      { hs : 'a
      ; vs : 'a
      }
    [@@deriving hardcaml]
  end

  module I = Interface.Empty

  module O = struct
    type 'a t =
      { gpio : 'a Gpio.t [@rtlprefix "gpio_"]
      ; vga : 'a Vga.t [@rtlprefix "vga_"]
      ; buzzer : 'a [@rtlname "buzzer"]
      }
    [@@deriving hardcaml]
  end

  let pin_groups = []
  let sdc_constraints = []
end

module Three_parts_de10_lite = Quartzite.Board.Make (struct
    include De10_lite
    module Peripherals = Three_parts
  end)

module Three_parts_board = Design.Make (Three_parts_de10_lite)

let show_three_parts design =
  let module Sim = Three_parts_board.Sim in
  let sim = Sim.create_simple design in
  Sim.release_reset sim;
  Sim.set_switches sim 0b0000001011;
  Sim.cycles sim 1;
  let outputs = Sim.Physical.peripheral_outputs sim in
  printf
    "leds=%s gpio=%s hs=%s vs=%s buzzer=%s\n"
    (Bits.to_bstr (Sim.Physical.leds sim))
    (Bits.to_bstr !(outputs.gpio.data))
    (Bits.to_bstr !(outputs.vga.hs))
    (Bits.to_bstr !(outputs.vga.vs))
    (Bits.to_bstr !(outputs.buzzer))
;;

let%expect_test "two of three peripherals and the LEDs in one expression" =
  let open Three_parts_board in
  show_three_parts (fun (i : Signal.t I.t) ->
    { empty_output with leds = i.switches }
    |> O.update_peripherals ~f:(fun p ->
      { p with
        gpio = { data = Signal.select i.switches 3 0 }
      ; vga = { hs = Signal.bit i.switches 0; vs = Signal.bit i.switches 1 }
      }));
  [%expect {| leds=0000001011 gpio=1011 hs=1 vs=1 buzzer=0 |}]
;;

let%expect_test "a second [update_peripherals] keeps the first one's fields" =
  let open Three_parts_board in
  show_three_parts (fun (i : Signal.t I.t) ->
    { empty_output with leds = i.switches }
    |> O.update_peripherals ~f:(fun p ->
      { p with gpio = { data = Signal.select i.switches 3 0 } })
    |> O.update_peripherals ~f:(fun p ->
      { p with vga = { hs = Signal.vdd; vs = Signal.gnd } }));
  [%expect {| leds=0000001011 gpio=1011 hs=1 vs=0 buzzer=0 |}]
;;
