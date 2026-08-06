(* board_intf.ml *)
open! Core

(** What a board has to provide.

    A board author writes [Basic] and passes it through [Board.Make], which fills in the
    pin lists and checks a few invariants the type system can't express. [S] is what comes
    out the other side.

    Don't seal a board with [module De10_lite : Board_intf.S =...].
    That hides the record fields of every peripheral's [I] and [O], so nobody can
    write a design against them. [Board.Make] keeps them visible. If you want the
    conformance stated somewhere, do it separately:

    {[
      module _ : Board_intf.S = De10_lite
    ]} *)

(** The parts of a board that are the same whether or not the pin lists have been filled
    in. You don't write this directly; see [Basic] and [S] below. *)
module type Without_pins = sig
  (** {1 Identity} *)

  (** e.g. "DE10-Lite". *)
  val name : string

  (** Full ordering code, e.g. "10M50DAF484C7G". *)
  val device : string

  module Device : Device_intf.S

  (** {1 Clocks} *)

  (** Every oscillator wired to the FPGA. Must be non-empty and must include
      [primary_clock]; [Board.Make] checks both. *)
  val clocks : Clock.t list

  val primary_clock : Clock.t

  (** {1 Counts. Zero means the board doesn't have any.} *)

  val num_switches : int
  val num_keys : int

  (** The main LED bank (LEDR on the DE boards). *)
  val num_red_leds : int

  (** Seven-segment digits. Unlike the counts above, zero is fine here: a list of length
      zero contributes no ports, whereas there's no such thing as a zero-width signal. *)
  val num_seven_segment : int

  (** {1 Polarity. Varies by board, and users should never see it.} *)

  val keys_active_low : bool
  val seven_segment_active_low : bool

  (** {1 RTL port names}

      What the generated top level calls its fixed ports. These have to match the [port]
      values in the pin table, because [Constraints] assigns pins by name and Quartus just
      ignores an assignment to a port that doesn't exist. [Test_project] compares the two
      rather than trusting them to line up.

      Clock port names aren't here, because they're already in [Clock.port]. *)

  val switches_port : string
  val keys_port : string
  val leds_port : string

  (** Digits are [seven_segment_port ^ index]: "hex0", "hex1", and so on. *)
  val seven_segment_port : string

  (** {1 Timing} *)

  (** Pins there's no point running timing analysis on: mechanical inputs and things a
      human looks at. [Constraints] turns these into set_false_path, which stops the
      timing report filling up with meaningless I/O failures on switches and LEDs.

      Note this is deliberately not "all inputs" and "all outputs". VGA and SDRAM pins are
      outputs too, and false-pathing those would throw away analysis that matters. A board
      should build these lists out of its own pin groups rather than naming ports by hand,
      so a board with eight displays covers all eight without a second edit. *)
  val asynchronous_inputs : Pin.t list

  val asynchronous_outputs : Pin.t list

  (** {1 Peripherals}

      Everything the board has beyond the switches, keys, LEDs and displays above: VGA and
      SDRAM on one board, HDMI and Ethernet on another, nothing at all on a third. A board
      with none of it says [Peripheral.None].

      Deliberately one slot rather than a field per peripheral. Named fields would mean
      this signature deciding, on every board's behalf, which peripherals exist: VGA is on
      the DE10-Lite and the DE2-115 but not on most newer boards, and a slot for it would
      force every board without one to write [module Vga = Peripheral.None] just to
      compile. It would also mean nothing in core could be added or removed without
      editing [Board.Make], [Constraints], [Rtl_generator] and [User_application] together.

      With one slot, a board composes whatever it has into a single interface, and adding
      a peripheral to a board touches only that board. Nothing in core knows the name of
      any peripheral.

      Note this is also how anything optional has to be expressed at all. A count of zero
      has nowhere to go, because Hardcaml has no zero-width signal and [x : 'a [@bits 0]]
      doesn't compile, whereas [Peripheral.None] costs nothing. *)
  module Peripherals : Peripheral.S

  (** {1 Quartus global assignments specific to this board or device} *)

  val extra_global_assignments : string list

  (** {1 Verification} *)

  (** Where Intel's reference project for this board lives, relative to the University
      Program tree.

      TODO: nothing reads this yet. [Test_pins] does compare the DE10-Lite's pin table
      against that reference, but the path is written into the test rather than taken from
      here. Wiring the test to this field is what would make the check generic over
      boards. *)
  val reference_qsf : string option
end

(** What a board author writes. *)
module type Basic = sig
  include Without_pins

  module Pins : sig
    (** Clocks, switches, keys, LEDs and seven-segment: what every design gets.

        Peripheral pins are deliberately not listed here. They come from the peripherals
        themselves, so turning a peripheral on can't leave its pins out of the .qsf. *)
    val core : Pin.t list
  end
end

(** A board once [Board.Make] has finished with it. *)
module type S = sig
  include Without_pins

  module Pins : sig
    val core : Pin.t list

    (** [core] plus the pins of every peripheral. Derived rather than written down, so it
        can't fall out of step with the peripherals. *)
    val all : Pin.t list

    (** [all] split up by peripheral, so the generated .qsf is readable. Empty groups are
        dropped. *)
    val groups : (string * Pin.t list) list
  end
end

(** What you can do to a board while it runs.

    Shared so that a test written against a simulation can later be pointed at real
    hardware without changing: [Board_sim] runs cycles, and a hardware backend would sleep
    and talk to the board over JTAG.

    Everything here is in the same positive logic a design sees. [press] means the button
    is down, whatever the board does with the pin, and [displays] gives you the character
    on the display rather than a bit pattern. *)
module type Runtime = sig
  type t

  val set_switch : t -> int -> bool -> unit

  (** Sets every switch at once from a bit pattern, switch 0 being the low bit. *)
  val set_switches : t -> int -> unit

  val press : t -> int -> unit
  val release : t -> int -> unit

  (** Lets time pass. A simulation runs the equivalent number of clock cycles; hardware
      would actually wait. *)
  val elapse : t -> Time_ns.Span.t -> unit

  val leds : t -> bool array

  (** What each display is showing, decoded back to a character. [None] means the segments
      spell nothing recognisable, and [Some ' '] means the display is blank

      A test that compares bit patterns passes just as happily when the common-anode
      inversion is missing. A test that says the display reads '4' does not. *)
  val displays : t -> char option array
end
