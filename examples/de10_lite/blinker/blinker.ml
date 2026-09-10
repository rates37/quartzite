(* blinker.ml *)

(* A DE10-Lite design that uses most fixed parts of the board interface

   - LEDR is a Larson scanner with SW0 up, and mirrors the switches with it down
   - {HEX1, HEX0} count up in hex once a second
   - {HEX5, HEX4} mirror the low two nibbles of the switches
   - holding KEY0 freezes the scanner
   - holding KEY1 blanks the LEDs

   Note there's no polarity anywhere below. The keys are active low on this board and the
   displays are common anode, but here [buttons] reads 1 when pressed and setting a
   segment bit lights that segment. [Rtl_generator] does the inverting.

   There are no widths written down either. [num_leds] comes from the board through
   [Design.Make], so the scanner is as wide as the board's LED bank.

   This is a library rather than the executable itself, so the tests in test/ can simulate
   it. The executable is main.ml. *)

open! Base
open Hardcaml
open Signal
open Quartzite
module Board = Design.Make (Quartzite_de10_lite.De10_lite)
open Board

(* [clock_spec] is the clock this design is being built for, and it is a parameter so the
   design can be tested. It defaults to the board's, where one tick of the 1 Hz counter
   below is 50 million clock cycles and Cyclesim would take minutes. A test builds the
   same design against a clock of a hundred hertz, so a tick is a hundred cycles, and runs
   the simulation at that frequency too. Copy this shape for any design with timing in it:
   nothing else makes wall-clock behaviour testable. *)
let create ?(clock_spec = primary_clock) (i : Signal.t I.t) =
  let spec = Reg_spec.create () ~clock:i.clock ~clear:i.clear in
  let tick = Utilities.strobe_hz ~clock_spec ~clock:i.clock ~clear:i.clear ~hz:1.0 in
  let advance = tick &: ~:(i.buttons.:(0)) in
  (* The scanner walks from one end of the LED bank to the other and back. [going_up] and
     [position] each depend on the other, so [going_up] gets declared as a wire first. *)
  let going_up = wire 1 in
  let position =
    reg_fb spec ~enable:advance ~width:(Int.ceil_log2 num_leds) ~f:(fun p ->
      mux2 going_up (p +:. 1) (p -:. 1))
  in
  going_up
  <== reg_fb spec ~enable:vdd ~width:1 ~f:(fun direction ->
    mux2 (position ==:. num_leds - 1) gnd (mux2 (position ==:. 0) vdd direction));
  let scanner =
    mux position (List.init num_leds ~f:(fun k -> of_int ~width:num_leds (1 lsl k)))
  in
  let counter =
    Utilities.free_running_counter ~clock:i.clock ~clear:i.clear ~enable:tick ~width:8
  in
  { empty_output with
    leds = mux2 i.buttons.:(1) (zero num_leds) (mux2 i.switches.:(0) scanner i.switches)
  ; seven_segment =
      [ Seven_segment.of_hex_nibble counter.:[3, 0]
      ; Seven_segment.of_hex_nibble counter.:[7, 4]
      ; Seven_segment.none (module Signal)
      ; Seven_segment.none (module Signal)
      ; Seven_segment.of_hex_nibble i.switches.:[3, 0]
      ; Seven_segment.of_hex_nibble i.switches.:[7, 4]
      ]
  }
;;
