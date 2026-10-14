(* A DE10-Lite design using most fixed parts of the board interface.

   - LEDR is a Larson scanner with SW0 up, and mirrors the switches with SW0 down
   - HEX1:HEX0 count up in hex once a second
   - HEX5:HEX4 mirror the low byte of the switches
   - holding KEY0 freezes the scanner
   - holding KEY1 blanks the LEDs

   No polarity is considered below. The keys are active low and the displays are common
   anode, but [i.buttons] reads 1 when pressed and a set segment bit is lit.
   [Rtl_generator] inverts both. No widths need to be specified, e.g., [num_leds] comes
   from the board. *)

open! Base
open Hardcaml
open Signal
open Quartzite
module Board = Design.Make (Quartzite_de10_lite.De10_lite)
open Board

(* [spec] is the clock frequency the design is built for. At the board's 50 MHz one tick of
   the 1 Hz counter is 50 million cycles. The test builds the design against a 100 Hz clock
   and simulates at that frequency too. *)
let create ?spec (i : Signal.t I.t) =
  let domain = primary_domain ?spec i in
  let reg_spec = Domain.reg_spec domain in
  let tick = Utilities.With_domain.strobe_hz ~domain ~hz:1.0 in
  let advance = tick &: ~:(i.buttons.:(0)) in
  (* [going_up] and [position] depend on each other, so [going_up] is a wire. *)
  let going_up = wire 1 in
  let position =
    reg_fb reg_spec ~enable:advance ~width:(Int.ceil_log2 num_leds) ~f:(fun p ->
      mux2 going_up (p +:. 1) (p -:. 1))
  in
  going_up
  <== reg_fb reg_spec ~enable:vdd ~width:1 ~f:(fun direction ->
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
      Displays.of_alist
        (module Signal)
        ~count:num_seven_segment
        [ 0, Seven_segment.display_hex ~digits:2 counter
        ; 4, Seven_segment.display_hex ~digits:2 i.switches.:[7, 0]
        ]
  }
;;
