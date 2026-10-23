(* A loopback through the DE10-Lite's GPIO header (JP1). The other board's copy of this
   example differs only in the board it names.

   - GPIO 0 drives the level of SW0
   - LED 0 shows GPIO 1, which only reads and has the FPGA's weak pull-up on
   - LED 1 shows GPIO 0 read back from its own pin

   Both reads pass through a two-register synchronizer, so each LED lags its pin by two
   clock cycles.

   GPIO 0 and GPIO 1 are pins 1 and 2 of the header, side by side, so one jumper joins
   them. With the jumper on, LED 0 follows SW0. With it off, the pull-up holds GPIO 1 high
   and LED 0 stays lit. Every other header pin floats. *)

open! Base
open Hardcaml
open Signal
open Quartzite
module Board = Design.Make (Quartzite_de10_lite.De10_lite)
module Gpio = Quartzite_de10_lite.Peripherals.Gpio
open Board

let driven = Gpio.Pin.of_index 0
let sensed = Gpio.Pin.of_index 1

let create (i : Signal.t I.t) =
  Gpio.weak_pull_up sensed;
  let header = i.peripherals.gpio in
  (* A header pin changes with no relation to the board clock, so each read passes
     through a synchronizer before it reaches a register. *)
  let read pin =
    Utilities.synchronizer (module Device.Attribute) ~clock:i.clock (Gpio.read header pin)
  in
  { empty_output with leds = uresize (concat_msb [ read driven; read sensed ]) num_leds }
  |> O.update_peripherals ~f:(fun p ->
    { p with gpio = Gpio.drive Gpio.tristated driven i.switches.:(0) })
;;
