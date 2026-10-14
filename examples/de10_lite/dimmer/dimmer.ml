(* A DE10-Lite design for the parts of [Utilities] that are seen, not counted.

   - LEDR0 to LEDR7 run at eight increasing duty cycles, 31/256 to 255/256, a brightness
     ramp
   - LEDR8 stays dark, for comparison with the dimmest step
   - LEDR9 lights for one second after each press of KEY0
   - HEX1:HEX0 count presses and HEX3:HEX2 count releases

   The two counts are [rising_edge] and [falling_edge] on one debounced input. While KEY0 is
   held, the press count has advanced and the release count has not. *)

open! Core
open Hardcaml
open Signal
open Quartzite
module Attribute = Quartzite_max10.Attribute
module Board = Design.Make (Quartzite_de10_lite.De10_lite)
open Board

let counter_bits = 8
let brightness_bits = 8
let flash_span = Time_ns.Span.of_sec 1.0
let ramp_leds = num_leds - 2

let create ?spec (i : Signal.t I.t) =
  let domain = primary_domain ?spec i in
  let reg_spec = Domain.reg_spec domain in
  let key =
    Utilities.With_domain.synchronizer (module Attribute) ~domain i.buttons.:(0)
  in
  let steady = Utilities.With_domain.debounce ~domain key in
  let pressed = Utilities.With_domain.rising_edge ~domain steady in
  let released = Utilities.With_domain.falling_edge ~domain steady in
  let counter ~enable =
    reg_fb reg_spec ~enable ~width:counter_bits ~f:(fun c -> c +:. 1)
  in
  let flash = Utilities.With_domain.pulse_stretcher ~span:flash_span ~domain pressed in
  let ramp =
    List.init ramp_leds ~f:(fun index ->
      let steps = 1 lsl brightness_bits in
      let duty = of_int ~width:brightness_bits (((index + 1) * steps / ramp_leds) - 1) in
      Utilities.With_domain.pwm ~domain ~bits:brightness_bits ~duty)
    |> concat_lsb
  in
  { empty_output with
    leds = flash @: gnd @: ramp
  ; seven_segment =
      Displays.of_alist
        (module Signal)
        ~count:num_seven_segment
        [ 0, Seven_segment.display_hex ~digits:2 (counter ~enable:pressed)
        ; 2, Seven_segment.display_hex ~digits:2 (counter ~enable:released)
        ]
  }
;;
