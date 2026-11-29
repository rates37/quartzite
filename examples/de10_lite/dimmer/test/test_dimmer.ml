open! Core
open Dimmer
open Board

let spec = { Board.primary_clock with frequency_hz = 1_000 }

let start () =
  let sim = Sim.create_simple ~clock:spec (create ~spec) in
  Sim.release_reset sim;
  sim
;;

let%expect_test "the LED bank is a ramp of duty cycles" =
  let sim = start () in
  let period = 256 in
  let lit = Array.create ~len:num_leds 0 in
  for _ = 1 to period do
    Sim.cycles sim 1;
    Array.iteri (Sim.leds sim) ~f:(fun index on ->
      if on then lit.(index) <- lit.(index) + 1)
  done;
  Array.iteri lit ~f:(fun index count ->
    printf "LEDR%d lit for %3d of %d cycles\n" index count period);
  [%expect
    {|
    LEDR0 lit for  31 of 256 cycles
    LEDR1 lit for  63 of 256 cycles
    LEDR2 lit for  95 of 256 cycles
    LEDR3 lit for 127 of 256 cycles
    LEDR4 lit for 159 of 256 cycles
    LEDR5 lit for 191 of 256 cycles
    LEDR6 lit for 223 of 256 cycles
    LEDR7 lit for 255 of 256 cycles
    LEDR8 lit for   0 of 256 cycles
    LEDR9 lit for   0 of 256 cycles
    |}]
;;

let%expect_test "presses and releases are counted separately" =
  let sim = start () in
  let show what = printf "%s\n%s" what (Sim.to_string sim) in
  Sim.press sim ~bounce:Utilities.default_debounce_window 0;
  Sim.elapse sim (Time_ns.Span.of_ms 50.0);
  show "holding KEY0:";
  Sim.release sim ~bounce:Utilities.default_debounce_window 0;
  Sim.elapse sim (Time_ns.Span.of_ms 50.0);
  show "after release:";
  [%expect
    {|
    holding KEY0:
    SW    ▼▼▼▼▼▼▼▼▼▼      LEDR  ●○●●●●●●●○
    KEY   [ ] [*]         HEX   [ ][ ][0][0][0][1]
    after release:
    SW    ▼▼▼▼▼▼▼▼▼▼      LEDR  ●○●●●●●○○○
    KEY   [ ] [ ]         HEX   [ ][ ][0][1][0][1]
    |}]
;;

let%expect_test "LEDR9 holds for a second after a press" =
  let sim = start () in
  Sim.press sim 0;
  let show what = printf "%-14s LEDR9 %b\n" what (Sim.leds sim).(9) in
  Sim.elapse sim (Time_ns.Span.of_ms 100.0);
  show "100 ms in:";
  Sim.elapse sim (Time_ns.Span.of_ms 800.0);
  show "900 ms in:";
  Sim.elapse sim (Time_ns.Span.of_ms 200.0);
  show "1100 ms in:";
  [%expect
    {|
    100 ms in:     LEDR9 true
    900 ms in:     LEDR9 true
    1100 ms in:    LEDR9 false
    |}]
;;
