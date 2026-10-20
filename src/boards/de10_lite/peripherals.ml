open! Base

(* TODO: Arduino header and the ADXL345 accelerometer are not wired up.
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

module Sdram = Quartzite_drivers.Sdram.Make (struct
    let data_bits = 16
    let row_bits = 13
    let column_bits = 10
    let bank_bits = 2
    let chips = 1
    let cas_latency = 3
    let chip = Quartzite_drivers.Sdram.Chip.is42s16320d_7
    let pins = Pins.sdram
  end)

(* [Gpio], [Vga], and [Sdram] name their own ports after their pins so the fields don't need
   [@rtlprefix]. *)
module I = struct
  type 'a t =
    { gpio : 'a Gpio.I.t
    ; sdram : 'a Sdram.I.t
    }
  [@@deriving sexp_of, hardcaml]
end

module O = struct
  type 'a t =
    { gpio : 'a Gpio.O.t
    ; vga : 'a Vga.O.t
    ; sdram : 'a Sdram.O.t
    }
  [@@deriving sexp_of, hardcaml]
end

let pin_groups = Gpio.pin_groups @ Vga.pin_groups @ Sdram.pin_groups
let sdc_constraints = Gpio.sdc_constraints @ Vga.sdc_constraints @ Sdram.sdc_constraints
let tristate_ports = Gpio.tristate_ports @ Vga.tristate_ports @ Sdram.tristate_ports
