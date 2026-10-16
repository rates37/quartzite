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
  let tristate_ports = []
end

module _ : Peripheral.S = Green_leds

module Gpio = Quartzite_drivers.Gpio.Make (struct
    let pins = Pins.gpio
  end)

module Vga = Quartzite_drivers.Vga.Make (struct
    let red_bits = 8
    let green_bits = 8
    let blue_bits = 8

    module Dac = Quartzite_drivers.Vga.Adv7123

    let pins = Pins.vga
  end)

(* [Gpio] and [Vga] name their own ports after their pins so the fields don't need
   [@rtlprefix]. *)
module I = struct
  type 'a t = { gpio : 'a Gpio.I.t } [@@deriving sexp_of, hardcaml]
end

module O = struct
  type 'a t =
    { green_leds : 'a Green_leds.O.t
    ; gpio : 'a Gpio.O.t
    ; vga : 'a Vga.O.t
    }
  [@@deriving sexp_of, hardcaml]
end

let pin_groups = Green_leds.pin_groups @ Gpio.pin_groups @ Vga.pin_groups

let sdc_constraints =
  Green_leds.sdc_constraints @ Gpio.sdc_constraints @ Vga.sdc_constraints
;;

let tristate_ports = Green_leds.tristate_ports @ Gpio.tristate_ports @ Vga.tristate_ports
