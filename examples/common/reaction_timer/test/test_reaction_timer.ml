open! Core
open Reaction_timer
open Board

(* 10 kHz: a millisecond is 10 cycles, so a round of several seconds simulates quickly. *)
let spec = { Board.primary_clock with frequency_hz = 10_000 }

let start ~stopwatch =
  let sim = Sim.create_simple ~clock:spec (create ~spec) in
  Sim.release_reset sim;
  Sim.set_switches sim (if stopwatch then 1 else 0);
  sim
;;

let ms n = Time_ns.Span.of_int_ms n

(* A press held for 50 ms, long enough to pass the 5 ms debounce. *)
let tap sim key =
  Sim.press sim key;
  Sim.elapse sim (ms 50);
  Sim.release sim key;
  Sim.elapse sim (ms 50)
;;

(* The four rightmost displays as text, left to right. *)
let text sim =
  let displays = Sim.displays sim in
  String.of_char_list
    (List.map [ 3; 2; 1; 0 ] ~f:(fun index -> Option.value displays.(index) ~default:'?'))
;;

let lit sim = (Sim.leds sim).(0)

(* Steps in 1 ms until LED 0 lights, and returns how long that took. *)
let wait_for_light sim =
  let rec loop elapsed =
    if lit sim || elapsed > 10_000
    then elapsed
    else (
      Sim.elapse sim (ms 1);
      loop (elapsed + 1))
  in
  loop 0
;;

let%expect_test "a round: wait for the light, press, read the time" =
  let sim = start ~stopwatch:false in
  printf "before the round: [%s] lit %b\n" (text sim) (lit sim);
  (* The first key starts the round. The displays go blank while it waits. *)
  tap sim 0;
  printf "waiting:          [%s] lit %b\n" (text sim) (lit sim);
  (* The light comes on after a wait of 1 to 4 seconds. *)
  let waited = wait_for_light sim in
  printf
    "the light came on between 1 and 4.1 s after the press: %b\n"
    (waited + 100 >= 1000 && waited + 100 <= 4100);
  (* Pressing 250 ms later stops the time. The press counts from the end of the 5 ms
     debounce, so the time reads a few ms more than 250. *)
  Sim.elapse sim (ms 250);
  tap sim 0;
  Sim.elapse sim (ms 1);
  printf "after the press:  [%s] lit %b\n" (text sim) (lit sim);
  [%expect
    {|
    before the round: [0000] lit false
    waiting:          [    ] lit false
    the light came on between 1 and 4.1 s after the press: true
    after the press:  [0255] lit false
    |}]
;;

let%expect_test "pressing before the light shows Err" =
  let sim = start ~stopwatch:false in
  tap sim 0;
  Sim.elapse sim (ms 300);
  tap sim 0;
  printf "[%s] lit %b\n" (text sim) (lit sim);
  [%expect {| [ Err] lit false |}]
;;

let%expect_test "the second key shows the best time" =
  let sim = start ~stopwatch:false in
  let best () =
    Sim.press sim 1;
    Sim.elapse sim (ms 20);
    let shown = text sim in
    Sim.release sim 1;
    Sim.elapse sim (ms 20);
    shown
  in
  printf "before any round: [%s]\n" (best ());
  let round reaction_ms =
    tap sim 0;
    ignore (wait_for_light sim : int);
    Sim.elapse sim (ms reaction_ms);
    tap sim 0;
    printf "a round of about %d ms: [%s], best [%s]\n" reaction_ms (text sim) (best ())
  in
  (* A slower round does not replace the best. *)
  round 400;
  round 200;
  round 600;
  [%expect
    {|
    before any round: [----]
    a round of about 400 ms: [0405], best [0405]
    a round of about 200 ms: [0205], best [0205]
    a round of about 600 ms: [0605], best [0205]
    |}]
;;

let%expect_test "the stopwatch starts, stops and resets" =
  let sim = start ~stopwatch:true in
  printf "at rest:         [%s] lit %b\n" (text sim) (lit sim);
  tap sim 0;
  Sim.elapse sim (Time_ns.Span.of_sec 2.5);
  printf "running:         [%s] lit %b\n" (text sim) (lit sim);
  tap sim 0;
  let stopped = text sim in
  Sim.elapse sim (Time_ns.Span.of_sec 1.0);
  printf
    "stopped, 1 s on: [%s] unchanged %b\n"
    (text sim)
    (String.equal stopped (text sim));
  tap sim 1;
  printf "reset:           [%s] lit %b\n" (text sim) (lit sim);
  [%expect
    {|
    at rest:         [0000] lit false
    running:         [0260] lit true
    stopped, 1 s on: [0260] unchanged true
    reset:           [0000] lit false
    |}]
;;

let%expect_test "the stopwatch lights the decimal point after the seconds" =
  let sim = start ~stopwatch:true in
  Sim.cycles sim 1;
  List.iter [ 3; 2; 1; 0 ] ~f:(fun index ->
    printf
      "display %d: decimal point %b\n"
      index
      (Quartzite.Seven_segment.decimal_point_is_lit
         ~active_low:seven_segment_active_low
         (Sim.Physical.display sim index)));
  [%expect
    {|
    display 3: decimal point false
    display 2: decimal point true
    display 1: decimal point false
    display 0: decimal point false
    |}]
;;
