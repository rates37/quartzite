open! Base
open Hardcaml
open Quartzite

(** The DE10-Lite's peripherals beyond the switches, keys, LEDs and displays.

    The 2x20 GPIO header (JP1) is wired up. VGA, SDRAM, the Arduino header and the ADXL345
    accelerometer are not yet.

    A design drives the header through [peripherals]:

    {[
      { empty_output with leds = ... }
      |> O.update_peripherals ~f:(fun _ ->
        { gpio = Peripherals.Gpio.drive Peripherals.Gpio.tristated pin value })
    ]}

    Both records are transparent. *)

(** The 36 I/O pins of the GPIO header ([gpio\[0\]] to [gpio\[35\]]). 3.3 V and not
    5 V tolerant. See [Quartzite_drivers.Gpio]. *)
module Gpio : module type of Quartzite_drivers.Gpio.Make (struct
    let pins = Pins.gpio
  end)

module I : sig
  type 'a t = { gpio : 'a Gpio.I.t } [@@deriving sexp_of]

  include Interface.S with type 'a t := 'a t
end

module O : sig
  type 'a t = { gpio : 'a Gpio.O.t } [@@deriving sexp_of]

  include Interface.S with type 'a t := 'a t
end

val pin_groups : (string * Pin.t list) list
val sdc_constraints : Sdc.t list
val tristate_ports : Tristate_wrapper.Port.t list
