(* test_board_tour.ml *)

(* Tests for the board tour, run against a simulation of the whole board.

   Everything here goes through [Board.Sim], which simulates the real top level rather
   than the design on its own, so what these check is what the board would actually do:
   pins, key inversion, display packing etc. *)

open! Core
open Hardcaml
open Board_tour
open Board

(* The design ticks once a second. Building it for a 100 Hz clock rather than the board's
   50 MHz makes that 100 cycles instead of 50 million, so a test can watch the counter
   advance. The simulation is told the same clock, so [Sim.elapse] agrees with it. *)
let clock_spec = { Board.primary_clock with frequency_hz = 100 }
let cycles_per_tick = 100

let start () =
  let sim = Sim.create_simple ~clock:clock_spec (create ~clock_spec) in
  Sim.release_reset sim;
  sim
;;

let ticks sim n = Sim.cycles sim (n * cycles_per_tick)

let%expect_test "with SW0 down the LEDs mirror the switches" =
  let sim = start () in
  Sim.set_switches sim 0b0110100110;
  Sim.cycles sim 1;
  print_string (Sim.to_ascii sim);
  [%expect
    {|
    SW    ▼▲▲▼▲▼▼▲▲▼      LEDR  ○●●○●○○●●○
    KEY   [ ] [ ]         HEX   [A][6][ ][ ][0][0]
    |}]
;;

let%expect_test "with SW0 up the LEDs are a scanner" =
  let sim = start () in
  (* SW0 selects the scanner, and is itself the low switch, so it shows up in HEX4. *)
  Sim.set_switches sim 0b0000000001;
  Sim.cycles sim 1;
  print_string (Sim.to_ascii sim);
  (* It walks up one position per tick. *)
  List.iter [ 1; 2; 3 ] ~f:(fun n ->
    ticks sim 1;
    printf "after %d tick(s): LEDR %s\n" n (Bits.to_bstr (Sim.Physical.leds sim)));
  [%expect
    {|
    SW    ▼▼▼▼▼▼▼▼▼▲      LEDR  ○○○○○○○○○●
    KEY   [ ] [ ]         HEX   [0][1][ ][ ][0][0]
    after 1 tick(s): LEDR 0000000010
    after 2 tick(s): LEDR 0000000100
    after 3 tick(s): LEDR 0000001000
    |}]
;;

let%expect_test "holding KEY0 freezes the scanner" =
  let sim = start () in
  Sim.set_switches sim 0b0000000001;
  ticks sim 3;
  let before = Sim.Physical.leds sim in
  Sim.press sim 0;
  ticks sim 5;
  let held = Sim.Physical.leds sim in
  Sim.release sim 0;
  ticks sim 1;
  let after = Sim.Physical.leds sim in
  printf "before   %s\n" (Bits.to_bstr before);
  printf "held     %s  (frozen: %b)\n" (Bits.to_bstr held) (Bits.equal before held);
  printf "released %s  (moved:  %b)\n" (Bits.to_bstr after) (not (Bits.equal held after));
  [%expect
    {|
    before   0000001000
    held     0000001000  (frozen: true)
    released 0000010000  (moved:  true)
    |}]
;;

let%expect_test "holding KEY1 blanks the LEDs" =
  let sim = start () in
  Sim.set_switches sim 0b1111111110;
  Sim.cycles sim 1;
  printf "released: LEDR %s\n" (Bits.to_bstr (Sim.Physical.leds sim));
  Sim.press sim 1;
  Sim.cycles sim 1;
  printf "pressed:  LEDR %s\n" (Bits.to_bstr (Sim.Physical.leds sim));
  print_string (Sim.to_ascii sim);
  [%expect
    {|
    released: LEDR 1111111110
    pressed:  LEDR 0000000000
    SW    ▲▲▲▲▲▲▲▲▲▼      LEDR  ○○○○○○○○○○
    KEY   [*] [ ]         HEX   [F][E][ ][ ][0][0]
    |}]
;;

let%expect_test "HEX5:HEX4 mirror the switch nibbles" =
  let sim = start () in
  List.iter [ 0x00; 0x42; 0xAF ] ~f:(fun value ->
    Sim.set_switches sim value;
    Sim.cycles sim 1;
    let displays = Sim.displays sim in
    printf
      "switches 0x%02X -> HEX5 %s HEX4 %s\n"
      value
      (Option.value_map displays.(5) ~default:"?" ~f:Char.to_string)
      (Option.value_map displays.(4) ~default:"?" ~f:Char.to_string));
  [%expect
    {|
    switches 0x00 -> HEX5 0 HEX4 0
    switches 0x42 -> HEX5 4 HEX4 2
    switches 0xAF -> HEX5 A HEX4 F
    |}]
;;

let%expect_test "HEX1:HEX0 count up, one per tick" =
  let sim = start () in
  let show () =
    let displays = Sim.displays sim in
    printf
      "%s%s\n"
      (Option.value_map displays.(1) ~default:"?" ~f:Char.to_string)
      (Option.value_map displays.(0) ~default:"?" ~f:Char.to_string)
  in
  show ();
  List.iter [ 1; 1; 1; 13 ] ~f:(fun n ->
    ticks sim n;
    show ());
  [%expect
    {|
    00
    01
    02
    03
    10
    |}]
;;

let%expect_test "the counter advances once per second of simulated time" =
  let sim = start () in
  let show what =
    let displays = Sim.displays sim in
    printf
      "%-8s %s%s\n"
      what
      (Option.value_map displays.(1) ~default:"?" ~f:Char.to_string)
      (Option.value_map displays.(0) ~default:"?" ~f:Char.to_string)
  in
  show "start";
  List.iter [ 1; 2 ] ~f:(fun second ->
    Sim.elapse sim (Time_ns.Span.of_sec 1.0);
    show (Printf.sprintf "%ds" second));
  [%expect
    {|
    start    00
    1s       01
    2s       02
    |}]
;;

let%expect_test "the whole board at once" =
  (* What [to_ascii] is for: one glance tells you the scanner is running, KEY0 is down and
     the displays read what they should. *)
  let sim = start () in
  Sim.set_switches sim 0b0010010001;
  ticks sim 2;
  Sim.press sim 0;
  Sim.cycles sim 1;
  print_string (Sim.to_ascii sim);
  [%expect
    {|
    SW    ▼▼▲▼▼▲▼▼▼▲      LEDR  ○○○○○○○●○○
    KEY   [ ] [*]         HEX   [9][1][ ][ ][0][2]
    |}]
;;
