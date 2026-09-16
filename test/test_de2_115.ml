(* test_de2_115.ml *)

(* What is specific to the DE2-115.

   The conformance suite that every board has to pass is in [Board_tests], which runs it
   for this board. Anything that prints board-specific output belongs here instead,
   because a suite shared between boards can only agree on printing nothing. *)

open! Core
open Hardcaml
open Quartzite
module De2_115 = Quartzite_de2_115.De2_115
module Board = Design.Make (De2_115)

(* The board's .mli already ascribes [Board_intf.S], so this is a second opinion. *)
module _ : Board_intf.S = De2_115

(* Compile-time checks that nothing has been sealed. If any of these stops compiling, the
   board's .mli has started hiding things, and you won't be able to drive the green LEDs
   or pass a PLL to anything in [Quartzite_cyclone4]. *)
let _pll_identity (t : De2_115.Device.Pll.t) : Quartzite_cyclone4.Pll.t = t

let _peripheral_identity (o : Signal.t De2_115.Peripherals.O.t)
  : Signal.t Quartzite_de2_115.Peripherals.O.t
  =
  o
;;

let _drive_green_leds (i : Signal.t Board.I.t) : Signal.t Board.O.t =
  { Board.empty_output with
    peripherals = { green_leds = { leds = Signal.select i.switches 8 0 } }
  }
;;

let%expect_test "identity and counts" =
  print_s
    [%message
      ""
        ~name:(De2_115.name : string)
        ~device:(De2_115.device : string)
        ~family:(Family.to_string De2_115.Device.family : string)
        ~block_ram:(Block_ram.to_string De2_115.Device.block_ram : string)
        ~block_ram_blocks:(De2_115.Device.block_ram_blocks : int)
        ~jtag_idcode:(sprintf "0x%08X" De2_115.Device.jtag_idcode : string)];
  print_s
    [%message
      ""
        ~switches:(De2_115.num_switches : int)
        ~keys:(De2_115.num_keys : int)
        ~leds:(De2_115.num_leds : int)
        ~green_leds:(Quartzite_de2_115.Peripherals.Green_leds.num_leds : int)
        ~seven_segment:(De2_115.num_seven_segment : int)
        ~seven_segment_decimal_point:(De2_115.seven_segment_decimal_point : bool)
        ~keys_active_low:(De2_115.keys_active_low : bool)
        ~seven_segment_active_low:(De2_115.seven_segment_active_low : bool)];
  [%expect
    {|
    ((name DE2-115) (device EP4CE115F29C7) (family "Cyclone IV E")
     (block_ram M9K) (block_ram_blocks 432) (jtag_idcode 0x020F70DD))
    ((switches 18) (keys 4) (leds 18) (green_leds 9) (seven_segment 8)
     (seven_segment_decimal_point false) (keys_active_low true)
     (seven_segment_active_low true))
    |}]
;;

let%expect_test "clocks" =
  List.iter De2_115.clocks ~f:(fun clock ->
    printf
      !"%-8s %-10s %d Hz  %.1f ns%s\n"
      clock.name
      clock.port
      clock.frequency_hz
      (Clock.period_ns clock)
      (if Clock.equal clock De2_115.primary_clock then "  (primary)" else ""));
  [%expect
    {|
    clk50    clock_50   50000000 Hz  20.0 ns  (primary)
    clk50_2  clock2_50  50000000 Hz  20.0 ns
    clk50_3  clock3_50  50000000 Hz  20.0 ns
    |}]
;;

let _third_clock_by_name (i : Signal.t Board.I.t) = i.other_clocks.clk3

let%expect_test "the clocks a design can name" =
  List.iter
    De2_115.Clocks.(to_list (map2 port_names clocks ~f:(fun field clock -> field, clock)))
    ~f:(fun (field, (clock : Clock.t)) ->
      printf "i.other_clocks.%-5s %-10s %d Hz\n" field clock.port clock.frequency_hz);
  [%expect
    {|
    i.other_clocks.clk2  clock2_50  50000000 Hz
    i.other_clocks.clk3  clock3_50  50000000 Hz
    |}]
;;

let%expect_test "the board's pin groups and the I/O standards they use" =
  List.iter De2_115.Pins.groups ~f:(fun (name, pins) ->
    printf "%-12s %3d\n" name (List.length pins));
  printf
    "%-12s %3d of %d transcribed\n"
    "TOTAL"
    (List.length De2_115.Pins.all)
    (List.length Quartzite_de2_115.Pins.all);
  List.map De2_115.Pins.all ~f:(fun pin -> Io_standard.to_qsf_string pin.io_standard)
  |> List.sort_and_group ~compare:String.compare
  |> List.iter ~f:(fun group ->
    printf "%3d  %s\n" (List.length group) (List.hd_exn group));
  [%expect
    {|
    core          99
    green_leds     9
    TOTAL        108 of 108 transcribed
     72  2.5 V
     36  3.3-V LVTTL
    |}]
;;

let%expect_test "Cyclone IV E has neither an ADC nor user flash, and loads from an EPCS" =
  print_s
    [%message
      ""
        ~on_die_adc:(Option.is_some De2_115.Device.on_die_adc : bool)
        ~user_flash:(Option.is_some De2_115.Device.user_flash : bool)
        ~configuration_image:
          (De2_115.Device.configuration_image : [ `Pof | `Jic of string ])
        ~memory_initialisation_assignments:
          (De2_115.Device.memory_initialisation_assignments : (string * string) list)];
  [%expect
    {|
    ((on_die_adc false) (user_flash false) (configuration_image (Jic EPCS64))
     (memory_initialisation_assignments ()))
    |}]
;;

(* The same request as the DE10-Lite's, which solves to the same counters: the two
   families share the altpll limits. What differs is the family the megafunction is told
   it is generated for. *)
let%expect_test "a pixel clock off the board's oscillator" =
  let module Pll = Quartzite_cyclone4.Pll in
  let config =
    Pll.Config.create
      ~input:De2_115.primary_clock
      ~outputs:[ Pll.Output.create ~frequency_hz:25_175_000 () ]
      ()
    |> Or_error.ok_exn
  in
  print_s
    [%message
      ""
        ~factors:(Pll.Config.factors config : (int * int) list)
        ~actual_hz:(Pll.Config.actual_frequencies_hz config : float list)];
  List.iter (Pll.Config.parameters config) ~f:(fun parameter ->
    if String.equal (Parameter_name.to_string parameter.name) "intended_device_family"
    then print_s [%sexp (parameter : Parameter.t)]);
  [%expect
    {|
    ((factors ((145 288))) (actual_hz (25173611.111111112)))
    (intended_device_family (String "Cyclone IV E"))
    |}]
;;

let%expect_test "the green LEDs are a port of their own, driven by the design" =
  List.iter
    Board.Rtl_generator.Top.O.(to_list port_names_and_widths)
    ~f:(fun (port, width) -> printf "%s[%d]\n" port width);
  let sim =
    Board.Sim.create_simple (fun (i : Signal.t Board.I.t) ->
      { Board.empty_output with
        peripherals = { green_leds = { leds = Signal.select i.switches 8 0 } }
      })
  in
  Board.Sim.release_reset sim;
  Board.Sim.set_switches sim 0b10_0110_1001;
  Board.Sim.cycles sim 1;
  let green = !((Board.Sim.Physical.peripheral_outputs sim).green_leds.leds) in
  printf "LEDG %s\n" (Bits.to_bstr green);
  [%expect
    {|
    ledr[18]
    hex0[7]
    hex1[7]
    hex2[7]
    hex3[7]
    hex4[7]
    hex5[7]
    hex6[7]
    hex7[7]
    ledg[9]
    LEDG 001101001
    |}]
;;

let%expect_test "the decimal point a design drives reaches no pin" =
  let sim =
    Board.Sim.create_simple (fun (i : Signal.t Board.I.t) ->
      { Board.empty_output with
        seven_segment =
          Displays.of_alist
            (module Signal)
            ~count:Board.num_seven_segment
            [ ( 0
              , [ Seven_segment.with_decimal_point
                    (Seven_segment.of_hex_nibble (Signal.select i.switches 3 0))
                    (Signal.select i.switches 4 4)
                ] )
            ]
      })
  in
  Board.Sim.release_reset sim;
  List.iter [ 0x07; 0x17 ] ~f:(fun switches ->
    Board.Sim.set_switches sim switches;
    Board.Sim.cycles sim 1;
    let port = Board.Sim.Physical.display sim 0 in
    printf
      "switches %02x: HEX0 port %s reads %s\n"
      switches
      (Bits.to_bstr port)
      (Option.value_map (Board.Sim.displays sim).(0) ~default:"?" ~f:Char.to_string));
  (match Seven_segment.decimal_point_is_lit (Board.Sim.Physical.display sim 0) with
   | lit -> print_s [%message "read a decimal point" (lit : bool)]
   | exception exn -> print_s [%sexp (exn : exn)]);
  [%expect
    {|
    switches 07: HEX0 port 1111000 reads 7
    switches 17: HEX0 port 1111000 reads 7
    ("[decimal_point_is_lit] takes an 8-bit port, and this one has no decimal point"
     (width 7))
    |}]
;;

(* Negative control for the decimal point. Declaring one the pin table does not have
   makes every display port a bit wider than its pins, and the conformance check that
   compares ports against pin assignments has to say so. *)
module With_imaginary_decimal_points = Quartzite.Board.Make (struct
    include De2_115

    let seven_segment_decimal_point = true
  end)

let%expect_test "a board claiming decimal points its pins lack is caught" =
  Board_tests.check_ports_match_pins (module With_imaginary_decimal_points);
  [%expect
    {|
    ("Port width does not match its pin count" (board DE2-115) (port hex0)
     (rtl_width 8) (assigned_pins 7))
    ("Port width does not match its pin count" (board DE2-115) (port hex1)
     (rtl_width 8) (assigned_pins 7))
    ("Port width does not match its pin count" (board DE2-115) (port hex2)
     (rtl_width 8) (assigned_pins 7))
    ("Port width does not match its pin count" (board DE2-115) (port hex3)
     (rtl_width 8) (assigned_pins 7))
    ("Port width does not match its pin count" (board DE2-115) (port hex4)
     (rtl_width 8) (assigned_pins 7))
    ("Port width does not match its pin count" (board DE2-115) (port hex5)
     (rtl_width 8) (assigned_pins 7))
    ("Port width does not match its pin count" (board DE2-115) (port hex6)
     (rtl_width 8) (assigned_pins 7))
    ("Port width does not match its pin count" (board DE2-115) (port hex7)
     (rtl_width 8) (assigned_pins 7))
    |}]
;;

let%expect_test "the board, drawn" =
  let sim =
    Board.Sim.create_simple (fun (i : _ Board.I.t) ->
      { Board.empty_output with leds = i.switches })
  in
  Board.Sim.release_reset sim;
  Board.Sim.set_switches sim 0b10_0000_0110_1001_1011;
  Board.Sim.press sim 3;
  Board.Sim.cycles sim 1;
  print_string (Board.Sim.to_ascii sim);
  [%expect
    {|
    SW    ▲▼▼▼▼▼▼▲▲▼▲▼▼▲▲▼▲▲      LEDR  ●○○○○○○●●○●○○●●○●●
    KEY   [*] [ ] [ ] [ ]         HEX   [ ][ ][ ][ ][ ][ ][ ][ ]
    |}]
;;
