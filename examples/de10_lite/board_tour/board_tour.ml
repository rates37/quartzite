open! Base
open Hardcaml
open Signal
open Quartzite
module Board = Design.Make (Quartzite_de10_lite.De10_lite)
open Board

let create ?spec (i : Signal.t I.t) =
  let domain = primary_domain ?spec i in
  let reg_spec = Domain.reg_spec domain in
  let tick = Utilities.With_domain.strobe_hz ~domain ~hz:1.0 in
  let advance = tick &: ~:(i.buttons.:(0)) in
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
