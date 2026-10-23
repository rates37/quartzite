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
    gpio_i                 36
    dram_dq_i              16
    g_sensor_sdo            1
    g_sensor_int            2
    arduino_io_i           16
    arduino_reset_n         1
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
    gpio_o                 36
    gpio_oe                36
    vga_r                   4
    vga_g                   4
    vga_b                   4
    vga_hs                  1
    vga_vs                  1
    dram_addr              13
    dram_ba                 2
    dram_cas_n              1
    dram_cke                1
    dram_clk                1
    dram_cs_n               1
    dram_dq_o              16
    dram_dq_oe             16
    dram_dqm                2
    dram_ras_n              1
    dram_we_n               1
    g_sensor_cs_n           1
    g_sensor_sclk           1
    g_sensor_sdi            1
    arduino_io_o           16
    arduino_io_oe          16
    |}]
;;

(* The DE10-Lite with its peripherals taken away. *)
module Bare_de10_lite = Quartzite.Board.Make (struct
    include De10_lite
    module Peripherals = Peripheral.None
  end)

let%expect_test "an absent peripheral costs nothing" =
  let module Bare = User_application.Make (Bare_de10_lite) in
  let count (module P : Peripheral.S) =
    printf
      "peripherals: %d input, %d output ports\n"
      (List.length P.I.(to_list port_names))
      (List.length P.O.(to_list port_names))
  in
  count (module Peripheral.None);
  printf
    "total: %d input ports, %d output ports\n"
    (List.length Bare.I.(to_list port_names))
    (List.length Bare.O.(to_list port_names));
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
        arduino_io_i,
        arduino_reset_n,
        buttons,
        clear,
        clock,
        clock_adc,
        clock_clk2,
        dram_dq_i,
        g_sensor_int,
        g_sensor_sdo,
        gpio_i,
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
        hex_dp5,
        gpio_o,
        gpio_oe,
        vga_r,
        vga_g,
        vga_b,
        vga_hs,
        vga_vs,
        dram_addr,
        dram_ba,
        dram_cas_n,
        dram_cke,
        dram_clk,
        dram_cs_n,
        dram_dq_o,
        dram_dq_oe,
        dram_dqm,
        dram_ras_n,
        dram_we_n,
        g_sensor_cs_n,
        g_sensor_sclk,
        g_sensor_sdi,
        arduino_io_o,
        arduino_io_oe
    );

        input [9:0] switches;
        input [15:0] arduino_io_i;
        input arduino_reset_n;
        input [1:0] buttons;
        input clear;
        input clock;
        input clock_adc;
        input clock_clk2;
        input [15:0] dram_dq_i;
        input [1:0] g_sensor_int;
        input g_sensor_sdo;
        input [35:0] gpio_i;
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
        output [35:0] gpio_o;
        output [35:0] gpio_oe;
        output [3:0] vga_r;
        output [3:0] vga_g;
        output [3:0] vga_b;
        output vga_hs;
        output vga_vs;
        output [12:0] dram_addr;
        output [1:0] dram_ba;
        output dram_cas_n;
        output dram_cke;
        output dram_clk;
        output dram_cs_n;
        output [15:0] dram_dq_o;
        output [15:0] dram_dq_oe;
        output [1:0] dram_dqm;
        output dram_ras_n;
        output dram_we_n;
        output g_sensor_cs_n;
        output g_sensor_sclk;
        output g_sensor_sdi;
        output [15:0] arduino_io_o;
        output [15:0] arduino_io_oe;

        wire [15:0] _39;
        wire _41;
        wire [1:0] _46;
        wire [12:0] _54;
        wire [3:0] _57;
        wire [35:0] _60;
        wire [6:0] _63;
        wire [9:0] _37;
        assign _39 = 16'b0000000000000000;
        assign _41 = 1'b0;
        assign _46 = 2'b00;
        assign _54 = 13'b0000000000000;
        assign _57 = 4'b0000;
        assign _60 = 36'b000000000000000000000000000000000000;
        assign _63 = 7'b0000000;
        assign _37 = switches;
        assign leds = _37;
        assign hex_segments0 = _63;
        assign hex_dp0 = _41;
        assign hex_segments1 = _63;
        assign hex_dp1 = _41;
        assign hex_segments2 = _63;
        assign hex_dp2 = _41;
        assign hex_segments3 = _63;
        assign hex_dp3 = _41;
        assign hex_segments4 = _63;
        assign hex_dp4 = _41;
        assign hex_segments5 = _63;
        assign hex_dp5 = _41;
        assign gpio_o = _60;
        assign gpio_oe = _60;
        assign vga_r = _57;
        assign vga_g = _57;
        assign vga_b = _57;
        assign vga_hs = _41;
        assign vga_vs = _41;
        assign dram_addr = _54;
        assign dram_ba = _46;
        assign dram_cas_n = _41;
        assign dram_cke = _41;
        assign dram_clk = _41;
        assign dram_cs_n = _41;
        assign dram_dq_o = _39;
        assign dram_dq_oe = _39;
        assign dram_dqm = _46;
        assign dram_ras_n = _41;
        assign dram_we_n = _41;
        assign g_sensor_cs_n = _41;
        assign g_sensor_sclk = _41;
        assign g_sensor_sdi = _41;
        assign arduino_io_o = _39;
        assign arduino_io_oe = _39;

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
  let tristate_ports = []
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
