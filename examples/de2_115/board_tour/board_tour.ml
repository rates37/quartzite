(* board_tour.ml *)

(* A DE2-115 design that uses every part of the board a design can reach

   - LEDR is a Larson scanner with SW0 up, and mirrors the switches with it down
   - holding KEY0 freezes the scanner, and holding KEY1 blanks LEDR
   - LEDG3 to LEDG0 light while KEY3 to KEY0 are held
   - LEDG8, LEDG7 and LEDG6 blink once a second, each counted on its own clock input:
     CLOCK_50, CLOCK2_50 and CLOCK3_50
   - HEX7:HEX6 count up in hex once a second
   - HEX4 to HEX0 show all 18 switches in hex

   The same source shape as the DE10-Lite board tour. The keys are active low and the
   displays common anode on this board too, and [Rtl_generator] inverts both, so there is
   no polarity below. The scanner's width and the number of digits come from the board.

   This is a library rather than the executable itself, so the tests in test/ can simulate
   it. The executable is main.ml. *)

open! Base
open Hardcaml
open Signal
open Quartzite
module Board = Design.Make (Quartzite_de2_115.De2_115)
open Board

(* One bit that flips twice a second, so an LED driven by it blinks once a second.
   [clock_spec] is the clock it is counted on. *)
let blink ~clock_spec ~clock ~clear =
  let half_second = Utilities.strobe_hz ~clock_spec ~clock ~clear ~hz:2.0 in
  reg_fb (Reg_spec.create () ~clock ~clear) ~enable:half_second ~width:1 ~f:( ~: )
;;

(* [clock_spec] and [other_clock_specs] are the clocks this design is built for, and they
   are parameters so the design can be tested: see the DE10-Lite board tour, which explains
   the shape. *)
let create
      ?(clock_spec = primary_clock)
      ?(other_clock_specs = Quartzite_de2_115.Clocks.clocks)
      (i : Signal.t I.t)
  =
  let spec = Reg_spec.create () ~clock:i.clock ~clear:i.clear in
  let tick = Utilities.strobe_hz ~clock_spec ~clock:i.clock ~clear:i.clear ~hz:1.0 in
  let advance = tick &: ~:(i.buttons.:(0)) in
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
  (* [clear] is synchronous to the primary clock only. The other two inputs have no reset,
     so their registers start from the zero they are configured to. *)
  let heartbeats =
    [ blink ~clock_spec ~clock:i.clock ~clear:i.clear
    ; blink ~clock_spec:other_clock_specs.clk2 ~clock:i.other_clocks.clk2 ~clear:gnd
    ; blink ~clock_spec:other_clock_specs.clk3 ~clock:i.other_clocks.clk3 ~clear:gnd
    ]
  in
  let unused_green_leds =
    Quartzite_de2_115.Peripherals.Green_leds.num_leds - List.length heartbeats - num_keys
  in
  { O.leds = mux2 i.buttons.:(1) (zero num_leds) (mux2 i.switches.:(0) scanner i.switches)
  ; seven_segment =
      Displays.of_alist
        (module Signal)
        ~count:num_seven_segment
        [ 0, Seven_segment.display_hex ~digits:5 i.switches
        ; 6, Seven_segment.display_hex ~digits:2 counter
        ]
  ; peripherals =
      { green_leds =
          { leds = concat_msb (heartbeats @ [ zero unused_green_leds; i.buttons ]) }
      }
  }
;;
