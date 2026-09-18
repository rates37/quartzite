(* peripherals.mli *)
open! Base
open Quartzite

(** Everything on the DE10-Lite beyond the switches, keys, LEDs and displays that a design
    can reach: nothing, so far.

    The board has VGA, SDRAM, a GPIO header, an Arduino header and an ADXL345
    accelerometer, and none of them are wired up. Their pin assignments already exist in
    [Pins] and are not reachable from a design, because a peripheral's pins reach the
    generated .qsf through the peripheral itself.

    This is [Peripheral.None], so [I] and [O] contribute no ports, [pin_groups] is empty
    and [sdc_constraints] is empty. There are no record fields to hide yet, so unlike the
    DE2-115's green LEDs the interfaces are left sealed. Adding a peripheral means writing
    the records out here transparently. *)

include Peripheral.S
