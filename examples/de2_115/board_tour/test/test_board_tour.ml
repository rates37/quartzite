(* test_board_tour.ml *)

(* Tests for the DE2-115 board tour, run against a simulation of the whole board, through the
   real top level. *)

open! Core
open Hardcaml
open Board_tour_de2_115.Board_tour
open Board

(* The design ticks once a second. Building it for 100 Hz clocks rather than the board's
   50 MHz makes that 100 cycles instead of 50 million. The simulation is told the same
   primary clock, so [Sim.elapse] agrees with it. Cyclesim steps every register on every
   cycle whichever clock it names, so the other two inputs are given the same frequency. *)
let clock_spec = { Board.primary_clock with frequency_hz = 100 }
let slow (clock : Quartzite.Clock.t) = { clock with frequency_hz = 100 }

let other_clock_specs =
  Quartzite_de2_115.Clocks.map Quartzite_de2_115.Clocks.clocks ~f:slow
;;

let cycles_per_tick = 100

let start () =
  let sim = Sim.create_simple ~clock:clock_spec (create ~clock_spec ~other_clock_specs) in
  Sim.release_reset sim;
  sim
;;

let ticks sim n = Sim.cycles sim (n * cycles_per_tick)
let green_leds sim = !((Sim.Physical.peripheral_outputs sim).green_leds.leds)

let%expect_test
    "with SW0 down the red LEDs mirror the switches, and HEX4 to HEX0 read them"
  =
  let sim = start () in
  Sim.set_switches sim 0x2A5C6;
  Sim.cycles sim 1;
  print_string (Sim.to_ascii sim);
  [%expect
    {|
    SW    ▲▼▲▼▲▼▼▲▼▲▲▲▼▼▼▲▲▼      LEDR  ●○●○●○○●○●●●○○○●●○
    KEY   [ ] [ ] [ ] [ ]         HEX   [0][0][ ][2][A][5][C][6]
    |}]
;;

let%expect_test "with SW0 up the red LEDs are a scanner" =
  let sim = start () in
  Sim.set_switches sim 1;
  Sim.cycles sim 1;
  List.iter [ 1; 2; 3 ] ~f:(fun n ->
    ticks sim 1;
    printf "after %d tick(s): LEDR %s\n" n (Bits.to_bstr (Sim.Physical.leds sim)));
  [%expect
    {|
    after 1 tick(s): LEDR 000000000000000010
    after 2 tick(s): LEDR 000000000000000100
    after 3 tick(s): LEDR 000000000000001000
    |}]
;;

let%expect_test "the scanner turns round at the top of all 18 LEDs" =
  let sim = start () in
  Sim.set_switches sim 1;
  List.iter [ 17; 1; 1 ] ~f:(fun n ->
    ticks sim n;
    printf "LEDR %s\n" (Bits.to_bstr (Sim.Physical.leds sim)));
  [%expect
    {|
    LEDR 100000000000000000
    LEDR 010000000000000000
    LEDR 001000000000000000
    |}]
;;

let%expect_test "KEY0 freezes the scanner and KEY1 blanks the red LEDs" =
  let sim = start () in
  Sim.set_switches sim 1;
  ticks sim 3;
  let before = Sim.Physical.leds sim in
  Sim.press sim 0;
  ticks sim 5;
  printf "held KEY0: frozen %b\n" (Bits.equal before (Sim.Physical.leds sim));
  Sim.release sim 0;
  Sim.press sim 1;
  Sim.cycles sim 1;
  printf "held KEY1: LEDR %s\n" (Bits.to_bstr (Sim.Physical.leds sim));
  [%expect
    {|
    held KEY0: frozen true
    held KEY1: LEDR 000000000000000000
    |}]
;;

let%expect_test "each key lights its green LED" =
  let sim = start () in
  List.init Board.num_keys ~f:Fn.id
  |> List.iter ~f:(fun key ->
    Sim.press sim key;
    Sim.cycles sim 1;
    printf "KEY%d: LEDG[3:0] %s\n" key (Bits.to_bstr (Bits.select (green_leds sim) 3 0));
    Sim.release sim key);
  [%expect
    {|
    KEY0: LEDG[3:0] 0001
    KEY1: LEDG[3:0] 0010
    KEY2: LEDG[3:0] 0100
    KEY3: LEDG[3:0] 1000
    |}]
;;

let%expect_test "LEDG8 to LEDG6 blink once a second" =
  (* LEDG7 and LEDG6 start half a period away from LEDG8. The power-on reset holds only
     the primary domain, and the other two counted through it. *)
  let sim = start () in
  List.iter [ 0.25; 0.5; 0.5; 0.5; 0.5 ] ~f:(fun seconds ->
    Sim.elapse sim (Time_ns.Span.of_sec seconds);
    printf "LEDG[8:6] %s\n" (Bits.to_bstr (Bits.select (green_leds sim) 8 6)));
  [%expect
    {|
    LEDG[8:6] 011
    LEDG[8:6] 100
    LEDG[8:6] 011
    LEDG[8:6] 100
    LEDG[8:6] 011
    |}]
;;

let%expect_test "HEX7:HEX6 count seconds" =
  let sim = start () in
  let show () =
    let displays = Sim.displays sim in
    printf
      "%s%s\n"
      (Option.value_map displays.(7) ~default:"?" ~f:Char.to_string)
      (Option.value_map displays.(6) ~default:"?" ~f:Char.to_string)
  in
  show ();
  List.iter [ 1; 1; 14 ] ~f:(fun n ->
    ticks sim n;
    show ());
  [%expect
    {|
    00
    01
    02
    10
    |}]
;;
