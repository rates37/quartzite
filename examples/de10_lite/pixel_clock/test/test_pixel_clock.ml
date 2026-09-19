(* test_pixel_clock.ml *)

(* Tests for the pixel clock example, run against a simulation of the whole board.

   A PLL is the one thing in a design that a cycle simulator cannot reproduce, so read the
   note above the last test before taking anything here as evidence about a clock
   frequency. What is worth testing in simulation is everything around the PLL: that the
   derived domain is held in reset until the PLL locks, and that the design elaborates and
   runs at all. The frequency itself is settled by the solver's own numbers, below, and by
   the timing report of a real compile. *)

open! Core
open Hardcaml
open Quartzite
open Pixel_clock
open Board
module Pll = Device.Pll

(* What the library solved for. These are the numbers the megafunction is given, and the
   ones Quartus reads back in the timing report of a compiled design. *)
let%expect_test "the counters the PLL is configured with" =
  printf "requested  %d Hz\n" pixel_clock_hz;
  printf
    "solved     multiply %d, divide %d, post-scale %s\n"
    (Pll.Config.multiply_by config)
    (Pll.Config.divide_by config)
    (Sexp.to_string [%sexp (Pll.Config.post_scale_counters config : int list)]);
  printf "vco        %.3f MHz\n" (Pll.Config.vco_hz config /. 1e6);
  printf
    "actual     %.3f Hz, %.3f ppm off\n"
    (List.hd_exn (Pll.Config.actual_frequencies_hz config))
    (List.hd_exn (Pll.Config.error_ppm config));
  print_s [%sexp (pixel_clock_spec : Clock.t)];
  [%expect
    {|
    requested  25175000 Hz
    solved     multiply 145, divide 8, post-scale (36)
    vco        906.250 MHz
    actual     25173611.111 Hz, -55.169 ppm off
    ((name pll_clk0) (port pll_clk0) (frequency_hz 25173611))
    |}]
;;

(* [Pll.create] contributes this while the design elaborates, so a design cannot
   instantiate a PLL and leave the derived domain out of the timing analysis. *)
let%expect_test "the design declares its derived clock to the timing analyser" =
  let _circuit, _scope, build_inputs = Rtl_generator.circuit (create ~hz:1.0) in
  print_s [%sexp (Build_inputs.sdc_constraints build_inputs : Sdc.t list)];
  [%expect {| (Derive_pll_clocks) |}]
;;

let%expect_test "and it comes out in the .sdc" =
  let _circuit, _scope, build_inputs = Rtl_generator.circuit (create ~hz:1.0) in
  String.split_lines (Constraints.sdc ~build_inputs ())
  |> List.filter ~f:(fun line -> String.is_prefix line ~prefix:"derive")
  |> List.iter ~f:print_endline;
  [%expect
    {|
    derive_pll_clocks
    derive_clock_uncertainty
    |}]
;;

(* Cyclesim has one clock. The PLL's simulation model passes the reference clock through
   for every output, so a design built for a 25.17 MHz domain and simulated at 50 MHz runs
   that domain at twice the rate it would on the board. That is why the pixel blinker
   below toggles first, and it is the reason a simulation cannot tell you whether a PLL is
   configured correctly.

   Blinking at 1 MHz rather than 1 Hz is what makes this simulatable at all: at the
   board's rate one toggle is 50 million cycles. *)
let blink_hz = 1_000_000.

let start () =
  let sim = Sim.create (create ~hz:blink_hz) in
  Sim.release_reset sim;
  sim
;;

(* Cycle 0 is the end of the power-on reset, which is also the PLL's areset, so the lock
   delay starts there. The pixel blinker cannot toggle before the PLL reports lock and the
   two synchroniser stages have released the domain. Drive the pixel blinker from
   [i.clear] instead of the clear the PLL's domain carries and it toggles from cycle
   zero. *)
let%expect_test "the derived domain is held in reset until the PLL locks" =
  let sim = start () in
  let at = ref 0 in
  let show () =
    let leds = Bits.to_int (Sim.Physical.leds sim) in
    printf
      "%6d  %6d  %5d  %6d\n"
      !at
      ((leds lsr 9) land 1)
      ((leds lsr 1) land 1)
      (leds land 1)
  in
  printf "cycles  locked  pixel  system\n";
  show ();
  List.iter [ 4; 8; 10; 30; 40; 55 ] ~f:(fun cycle ->
    Sim.cycles sim (cycle - !at);
    at := cycle;
    show ());
  [%expect
    {|
    cycles  locked  pixel  system
         0       0      0       0
         4       0      0       0
         8       1      0       0
        10       1      0       0
        30       1      0       0
        40       1      1       0
        55       1      1       1
    |}]
;;

(* The counter behind each blinker is sized from the frequency of its own clock: at 1 MHz
   of blinking that is 50 cycles of the board's 50 MHz oscillator and 25 of the 25.17 MHz
   PLL output. Cyclesim clocks both domains at the same rate, so the intervals below are
   the counter lengths and nothing else.

   This is the mistake [Domain.t] exists to prevent. Build the pixel blinker against
   [primary_clock] rather than the domain [Pll.create] handed back and its interval
   becomes 50, which on the board is a blink at half the rate asked for.

   The first interval of each is longer than the rest: it is measured from cycle zero, and
   each counter starts when its domain comes out of reset. *)
let%expect_test "each blinker counts in cycles of the clock it runs on" =
  let sim = start () in
  let bit index = (Bits.to_int (Sim.Physical.leds sim) lsr index) land 1 in
  let pixel_bit = 1
  and system_bit = 0 in
  let previous = ref (bit pixel_bit, bit system_bit) in
  let last = ref (0, 0) in
  let gaps = ref ([], []) in
  for cycle = 1 to 200 do
    Sim.cycles sim 1;
    let now = bit pixel_bit, bit system_bit in
    if fst now <> fst !previous
    then (
      gaps := (cycle - fst !last) :: fst !gaps, snd !gaps;
      last := cycle, snd !last);
    if snd now <> snd !previous
    then (
      gaps := fst !gaps, (cycle - snd !last) :: snd !gaps;
      last := fst !last, cycle);
    previous := now
  done;
  print_s [%message "pixel" ~toggles_every:(List.rev (fst !gaps) : int list)];
  print_s [%message "system" ~toggles_every:(List.rev (snd !gaps) : int list)];
  [%expect
    {|
    (pixel (toggles_every (34 25 25 25 25 25 25)))
    (system (toggles_every (49 50 50 50)))
    |}]
;;
