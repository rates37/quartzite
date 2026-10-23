open! Base

module Gpio = Quartzite_drivers.Gpio.Make (struct
    let pins = Pins.gpio
  end)

module Vga_config = struct
  let red_bits = 4
  let green_bits = 4
  let blue_bits = 4

  module Dac = Quartzite_drivers.Vga.Resistor_ladder

  let pins = Pins.vga
end

module Vga = Quartzite_drivers.Vga.Make (Vga_config)

module Sdram_config = struct
  let data_bits = 16
  let row_bits = 13
  let column_bits = 10
  let bank_bits = 2
  let chips = 1
  let cas_latency = 3
  let chip = Quartzite_drivers.Sdram.Chip.is42s16320d_7
  let pins = Pins.sdram
end

module Sdram = Quartzite_drivers.Sdram.Make (Sdram_config)

module Arduino = Quartzite_drivers.Gpio.Make (struct
    let pins = Pins.arduino_io
  end)

module Accelerometer = Quartzite_drivers.Adxl345.Make (struct
    let pins = Pins.accelerometer
  end)

(* Drivers name their own ports after their pins so the fields don't need [@rtlprefix]. *)
module I = struct
  type 'a t =
    { gpio : 'a Gpio.I.t
    ; sdram : 'a Sdram.I.t
    ; accelerometer : 'a Accelerometer.I.t
    ; arduino : 'a Arduino.I.t
    ; arduino_reset_n : 'a [@rtlname "arduino_reset_n"]
    }
  [@@deriving sexp_of, hardcaml]
end

module O = struct
  type 'a t =
    { gpio : 'a Gpio.O.t
    ; vga : 'a Vga.O.t
    ; sdram : 'a Sdram.O.t
    ; accelerometer : 'a Accelerometer.O.t
    ; arduino : 'a Arduino.O.t
    }
  [@@deriving sexp_of, hardcaml]
end

let pin_groups =
  List.concat
    [ Gpio.pin_groups
    ; Vga.pin_groups
    ; Sdram.pin_groups
    ; Accelerometer.pin_groups
    ; Arduino.pin_groups
    ; [ "arduino_reset_n", Pins.arduino_reset_n ]
    ]
;;

let sdc_constraints =
  List.concat
    [ Gpio.sdc_constraints
    ; Vga.sdc_constraints
    ; Sdram.sdc_constraints
    ; Accelerometer.sdc_constraints
    ; Arduino.sdc_constraints
    ; [ Quartzite.Sdc.false_path_from_pins Pins.arduino_reset_n ]
    ]
;;

let tristate_ports =
  List.concat
    [ Gpio.tristate_ports
    ; Vga.tristate_ports
    ; Sdram.tristate_ports
    ; Accelerometer.tristate_ports
    ; Arduino.tristate_ports
    ]
;;
