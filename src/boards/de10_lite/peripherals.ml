open! Base

(* TODO: SDRAM, the Arduino header and the ADXL345 accelerometer are not wired up.
   Their pins are in [Pins]. Each becomes one more field of [I] and [O] below, with its
   pins and constraints added to the lists at the bottom. *)

module Gpio = Quartzite_drivers.Gpio.Make (struct
    let pins = Pins.gpio
  end)

module Vga = Quartzite_drivers.Vga.Make (struct
    let red_bits = 4
    let green_bits = 4
    let blue_bits = 4

    module Dac = Quartzite_drivers.Vga.Resistor_ladder

    let pins = Pins.vga
  end)

(* [Gpio] and [Vga] name their own ports after their pins so the fields don't need
   [@rtlprefix]. *)
module I = struct
  type 'a t = { gpio : 'a Gpio.I.t } [@@deriving sexp_of, hardcaml]
end

module O = struct
  type 'a t =
    { gpio : 'a Gpio.O.t
    ; vga : 'a Vga.O.t
    }
  [@@deriving sexp_of, hardcaml]
end

let pin_groups = Gpio.pin_groups @ Vga.pin_groups
let sdc_constraints = Gpio.sdc_constraints @ Vga.sdc_constraints
let tristate_ports = Gpio.tristate_ports @ Vga.tristate_ports
