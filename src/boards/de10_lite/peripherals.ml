(* peripherals.ml *)
open! Base
open Quartzite

(* Everything the DE10-Lite has beyond its switches, keys, LEDs and displays: VGA, SDRAM,
   the GPIO header, the Arduino header and the ADXL345 accelerometer.

   The board hands all of it to [Board_intf.S] as one [Peripheral.S]. Nothing in core
   knows any of these names. Filling one in is just a change to only this directory.

   TODO: none of them are wired up yet, so this is [Peripheral.None] and contributes no
   ports, no pins and no timing constraints. The pin assignments already exist in [Pins];
   they just aren't reachable. A peripheral's pins reach the generated .qsf through the
   peripheral itself, so they turn up exactly when the RTL that uses them does.

   To add one, write it as a [Peripheral.S] (an [I], an [O], its pins from [Pins] and any
   .sdc it needs), then replace the definition below with a record bundling the ones that
   exist. Something like:

   {[
     module I = struct
       type 'a t = { vga : 'a Vga.I.t [@rtlprefix "vga_"] } [@@deriving hardcaml]
     end
     ...
     let pin_groups = [ "vga", Pins.vga ]
   ]} *)

include Peripheral.None
