open! Base

(** Derives the rest of a board from a [Board_intf.Basic].

    [Pins.all] and [Pins.groups] are built from [Pins.core] and the peripherals' pins, so
    a pin added to a peripheral will be in the board's .qsf with no other changes.

    [Make] checks the invariants that the type system cannot express when it is applied.

    The result leaves [Device] and the peripherals transparent. Otherwise sealing them
    would hide the record fields of their [I] and [O] interfaces. *)

(** Lowercases [name] and replaces every character other than a letter or digit with an
    underscore. [Make] uses it to get [sanitised_name]. *)
val sanitise_name : string -> string

(** {1 Invariants}

    [Make] runs these checks in the order they are listed in. Each raises on the first
    problem it finds. They are exposed individually so a test can run one against a
    broken board without tripping the others as well. *)

(** [clocks] is non-empty and contains [primary_clock]. *)
val check_clocks : (module Board_intf.Basic) -> unit

(** Every clock in [Clocks] is in [clocks], is not [primary_clock], and appears once.
    Every clock in [clocks] is either [primary_clock] or in [Clocks]. An oscillator that
    no design can reach would otherwise still get a top-level port. *)
val check_named_clocks : (module Board_intf.Basic) -> unit

(** Every clock in [related_clock_groups] is in [clocks] and appears once, and every
    group has at least two clocks. A group of one would mean the same as no group. *)
val check_related_clock_groups : (module Board_intf.Basic) -> unit

(** [device] starts with [Device.part]. This fails for a board paired with the device
    module of a different chip. *)
val check_device : (module Board_intf.Basic) -> unit

(** [Switches], [Keys] and [Leds] are each either no port or one port at least one bit
    wide, and [num_seven_segment] is not negative. *)
val check_counts : (module Board_intf.Basic) -> unit

(** The fixed port names are non-empty, the ports of [Switches], [Keys] and [Leds] are in
    [Pins.core], which has a port for every display. *)
val check_port_names : (module Board_intf.Basic) -> unit

(** Every I/O bank used by [pins] has a single supply voltage, checked with
    [Io_bank.check] against the device's bank map. Skipped for a device with no bank map.
    [Make] passes [Pins.all], so peripheral pins are included. *)
val check_io_banks : (module Board_intf.Basic) -> pins:Pin.t list -> unit

(** Every [Peripherals.tristate_ports] entry names an input of [Peripherals.I] and an
    output and output enable of [Peripherals.O], each [width] bits wide, and its [pad] is
    the port of some of [pins] with one pin per bit. [Make] passes [Pins.all]. *)
val check_tristate_ports : (module Board_intf.Basic) -> pins:Pin.t list -> unit

module Make (B : Board_intf.Basic) :
  Board_intf.S
  with module Device = B.Device
   and module Peripherals = B.Peripherals
   and module Clocks = B.Clocks
   and module Switches = B.Switches
   and module Keys = B.Keys
   and module Leds = B.Leds
