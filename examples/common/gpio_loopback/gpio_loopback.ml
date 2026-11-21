(* A loopback through the board's GPIO header. It builds for any board with one, e.g., JP1
   on the DE10-Lite or JP5 on the DE2-115.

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
module Gpio = Target.Board.Peripherals.Gpio
module Board = Design.Make (Target.Board)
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
