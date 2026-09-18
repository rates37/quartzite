(* board.mli *)
open! Base

(** Fills in the parts of a board that can be worked out from the rest.

    [Pins.all] and [Pins.groups] are built from [Pins.core] and the board's peripherals
    instead of being written down, so they can't drift. Adding a pin to a peripheral gets
    it into the board's .qsf without any other changes needed.

    The invariants that the type system can't state are checked when the functor is
    applied. Board data is static, so that happens as soon as anything links the board.

    The result keeps [Device] and the peripherals transparent on purpose. Sealing them
    would hide the record fields of their [I] and [O] interfaces and leave users unable to
    write designs against them. *)

(** Lowercases [name] and replaces anything but a letter or digit with an underscore.
    [Make] applies this to a board's [name] to give [sanitised_name]. *)
val sanitise_name : string -> string

module Make (B : Board_intf.Basic) :
  Board_intf.S
  with module Device = B.Device
   and module Peripherals = B.Peripherals
   and module Clocks = B.Clocks
