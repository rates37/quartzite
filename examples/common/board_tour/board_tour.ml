(* A design using the fixed parts of the board: switches, keys, LEDs and displays. It
   runs on any supported board, and every width and position below comes from the
   board's counts.

   - The LEDs are a Larson scanner with SW0 up, and mirror the switches with SW0 down
   - The two leftmost displays count up in hex once a second
   - The displays to their right, from the rightmost, show the switches in hex, as many
     digits as fit
   - Holding the first key freezes the scanner
   - Holding the second key blanks the LEDs

   No polarity is considered below. On a board whose keys are active low and whose
   displays are common anode, [i.buttons] still reads 1 when pressed and a set segment
   bit is still lit. [Rtl_generator] inverts both. *)

open! Base
open Hardcaml
open Signal
open Quartzite
module Board = Design.Make (Target.Board)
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
  (* A board with fewer displays shows fewer digits, and one with none shows nothing. *)
  let counter_digits = Int.min 2 num_seven_segment in
  let switch_digits =
    Int.min ((num_switches + 3) / 4) (num_seven_segment - counter_digits)
  in
  let show ~at ~digits value =
    if digits = 0 then [] else [ at, Seven_segment.display_hex ~digits value ]
  in
  { empty_output with
    leds =
      mux2
        i.buttons.:(1)
        (zero num_leds)
        (mux2 i.switches.:(0) scanner (uresize i.switches num_leds))
  ; seven_segment =
      Displays.of_alist
        (module Signal)
        ~count:num_seven_segment
        (show ~at:(num_seven_segment - counter_digits) ~digits:counter_digits counter
         @ show ~at:0 ~digits:switch_digits i.switches)
  }
;;
