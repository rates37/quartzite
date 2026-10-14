open! Base
open Quartzite

(* TODO: VGA, SDRAM, the GPIO header, the Arduino header and the ADXL345 accelerometer are
   not wired up. Their pins are in [Pins], and reach the .qsf through a peripheral.

   To add: write as a [Peripheral.S] with an [I], an [O], its pins from [Pins] and
   any .sdc it needs. Then replace this definition with records bundling the peripherals,
   e.g.,:

   {[
     module I = struct
       type 'a t = { vga : 'a Vga.I.t [@rtlprefix "vga_"] } [@@deriving hardcaml]
     end
     ...
     let pin_groups = [ "vga", Pins.vga ]
   ]} *)
include Peripheral.None
