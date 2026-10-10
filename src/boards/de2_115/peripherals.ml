open! Base
open Hardcaml
open Quartzite

(* Not every board has green LEDs, so they are a [Peripheral.S]. The board passes one
   [Peripheral.S] to [Board_intf.S], so each peripheral is a field of the records below. *)
module Green_leds = struct
  let num_leds = List.length Pins.green_leds

  module I = Interface.Empty

  module O = struct
    type 'a t = { leds : 'a [@bits num_leds] [@rtlname "ledg"] }
    [@@deriving sexp_of, hardcaml]
  end

  let pin_groups = [ "green_leds", Pins.green_leds ]
  let sdc_constraints = [ Sdc.false_path_to_pins Pins.green_leds ]
end

module _ : Peripheral.S = Green_leds
module I = Interface.Empty

module O = struct
  type 'a t = { green_leds : 'a Green_leds.O.t } [@@deriving sexp_of, hardcaml]
end

let pin_groups = Green_leds.pin_groups
let sdc_constraints = Green_leds.sdc_constraints
