(* peripherals.ml *)
open! Base
open Hardcaml
open Quartzite

(* Green LEDs are a [Peripheral.S] since not all boards have them, and a board without them
   contributes nothing.

   The board hands [Board_intf.S] one [Peripheral.S], so each peripheral is a field of the
   records below. VGA, SDRAM and the rest become further fields. *)

module Green_leds = struct
  let num_leds = List.length Pins.green_leds

  module I = Interface.Empty

  module O = struct
    type 'a t = { leds : 'a [@bits num_leds] [@rtlname "ledg"] }
    [@@deriving sexp_of, hardcaml]
  end

  let pin_groups = [ "green_leds", Pins.green_leds ]

  (* A human looks at these, so there is nothing to analyse. *)
  let sdc_constraints = [ Sdc.false_path_to_pins Pins.green_leds ]
end

module _ : Peripheral.S = Green_leds
module I = Interface.Empty

module O = struct
  type 'a t = { green_leds : 'a Green_leds.O.t } [@@deriving sexp_of, hardcaml]
end

let pin_groups = Green_leds.pin_groups
let sdc_constraints = Green_leds.sdc_constraints
