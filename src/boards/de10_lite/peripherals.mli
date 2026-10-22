open! Base
open Hardcaml
open Quartzite

(** The DE10-Lite's peripherals beyond the switches, keys, LEDs and displays.

    Each part has a driver: the 2x20 GPIO header (JP1), the Arduino header, the VGA
    connector, the SDRAM and the ADXL345 accelerometer.

    A design drives them through [peripherals]:

    {[
      { empty_output with leds = ... }
      |> O.update_peripherals ~f:(fun p ->
        { p with gpio = Peripherals.Gpio.drive Peripherals.Gpio.tristated pin value })
    ]}

    Both records are transparent. *)

(** The 36 I/O pins of the GPIO header ([gpio\[0\]] to [gpio\[35\]]). 3.3 V and not
    5 V tolerant. See [Quartzite_drivers.Gpio]. *)
module Gpio : module type of Quartzite_drivers.Gpio.Make (struct
    let pins = Pins.gpio
  end)

(** The VGA connector: 4 bits per colour. See
    [Quartzite_drivers.Vga]. *)
module Vga : module type of Quartzite_drivers.Vga.Make (struct
    let red_bits = 4
    let green_bits = 4
    let blue_bits = 4

    module Dac = Quartzite_drivers.Vga.Resistor_ladder

    let pins = Pins.vga
  end)

(** The 64 MB SDRAM. See [Quartzite_drivers.Sdram]. *)
module Sdram : module type of Quartzite_drivers.Sdram.Make (struct
    let data_bits = 16
    let row_bits = 13
    let column_bits = 10
    let bank_bits = 2
    let chips = 1
    let cas_latency = 3
    let chip = Quartzite_drivers.Sdram.Chip.is42s16320d_7
    let pins = Pins.sdram
  end)

(** The ADXL345 accelerometer. See [Quartzite_drivers.Adxl345]. *)
module Accelerometer : module type of Quartzite_drivers.Adxl345.Make (struct
    let pins = Pins.accelerometer
  end)

(** The Arduino header's 16 digital pins, [arduino_io\[0\]] to [arduino_io\[15\]] as a
    second GPIO header. 3.3 V only, and not 5 V tolerant. The header's reset line is
    [I.arduino_reset_n]. *)
module Arduino : module type of Quartzite_drivers.Gpio.Make (struct
    let pins = Pins.arduino_io
  end)

module I : sig
  type 'a t =
    { gpio : 'a Gpio.I.t
    ; sdram : 'a Sdram.I.t
    ; accelerometer : 'a Accelerometer.I.t
    ; arduino : 'a Arduino.I.t
    ; arduino_reset_n : 'a (** The header's reset line, input only. *)
    }
  [@@deriving sexp_of]

  include Interface.S with type 'a t := 'a t
end

module O : sig
  type 'a t =
    { gpio : 'a Gpio.O.t
    ; vga : 'a Vga.O.t
    ; sdram : 'a Sdram.O.t
    ; accelerometer : 'a Accelerometer.O.t
    ; arduino : 'a Arduino.O.t
    }
  [@@deriving sexp_of]

  include Interface.S with type 'a t := 'a t
end

val pin_groups : (string * Pin.t list) list
val sdc_constraints : Sdc.t list
val tristate_ports : Tristate_wrapper.Port.t list
