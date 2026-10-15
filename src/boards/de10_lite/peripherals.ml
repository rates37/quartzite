open! Base

(* TODO: VGA, SDRAM, the Arduino header and the ADXL345 accelerometer are not wired up.
   Their pins are in [Pins]. Each becomes one more field of [I] and [O] below, with its
   pins and constraints added to the lists at the bottom. *)

module Gpio = Quartzite_drivers.Gpio.Make (struct
    let pins = Pins.gpio
  end)

(* [Gpio] names its own ports after its pins, so the field doesn't need [@rtlprefix]. *)
module I = struct
  type 'a t = { gpio : 'a Gpio.I.t } [@@deriving sexp_of, hardcaml]
end

module O = struct
  type 'a t = { gpio : 'a Gpio.O.t } [@@deriving sexp_of, hardcaml]
end

let pin_groups = Gpio.pin_groups
let sdc_constraints = Gpio.sdc_constraints
let tristate_ports = Gpio.tristate_ports
