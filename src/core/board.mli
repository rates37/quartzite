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

(** {1 The invariants}

    [Make] runs every check below, in the order they are listed here. Each raises on the
    first thing it finds wrong and returns unit otherwise. They are exposed one by one so
    a test can aim one at a deliberately broken board without reaching it through whatever
    else that board also gets wrong. *)

(** [clocks] is non-empty and contains [primary_clock]. *)
val check_clocks : (module Board_intf.Basic) -> unit

(** Every clock [Clocks] names is one of [clocks], is not [primary_clock], and is named
    once. Every clock in [clocks] is either [primary_clock] or named by [Clocks], so no
    design-invisible oscillator gets a top-level port. *)
val check_named_clocks : (module Board_intf.Basic) -> unit

(** Every clock [related_clock_groups] names is one of [clocks] and is named once, and
    every group holds at least two clocks. A group of one says nothing, since a clock in
    no group is already analysed against nothing else. *)
val check_related_clock_groups : (module Board_intf.Basic) -> unit

(** [device] starts with the part its [Device] module describes, which catches a board
    paired with the device module for a different chip. *)
val check_device : (module Board_intf.Basic) -> unit

(** [Switches], [Keys] and [Leds] are each no port or one port of at least one bit, and
    [num_seven_segment] is not negative. *)
val check_counts : (module Board_intf.Basic) -> unit

(** The fixed port names are non-empty, the ports of [Switches], [Keys] and [Leds] are
    ports of [Pins.core], and [Pins.core] has a port for every display
    [num_seven_segment] declares. *)
val check_port_names : (module Board_intf.Basic) -> unit

(** Every I/O bank [pins] reaches holds one supply voltage, by [Io_bank.check] against the
    device's bank map. No check for a device that ships no map. [Make] passes [Pins.all],
    so peripheral pins are included. *)
val check_io_banks : (module Board_intf.Basic) -> pins:Pin.t list -> unit

module Make (B : Board_intf.Basic) :
  Board_intf.S
  with module Device = B.Device
   and module Peripherals = B.Peripherals
   and module Clocks = B.Clocks
   and module Switches = B.Switches
   and module Keys = B.Keys
   and module Leds = B.Leds
