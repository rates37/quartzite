open! Core

(** The signatures a board implements.

    The board author writes [Basic] and passes it to [Board.Make], which derives the full
    pin lists and checks all invariants the type system can't express. The result is an
    [S].

    Do not seal a board with [module De10_lite : Board_intf.S = ...], because Sealing
    hides the record fields of every [I] and [O], and designs can no longer be written
    against them. State conformance separately:

    {[
      module _ : Board_intf.S = De10_lite
    ]} *)

(** The board's oscillators other than the primary clock as named fields.

    A design reads these through [User_application.I.other_clocks], so the design code
    uses the field names, e.g., [i.other_clocks.adc]. A board with one oscillator uses
    [No_other_clocks].

    The primary clock is kept out of this interface. [clear] is synchronised to it and
    [Board_sim.elapse] counts its cycles, so it has its own field.

    PLL outputs do not belong here. A design produces them interally and no board pin
    drives them. *)
module type Clocks = sig
  include Hardcaml.Interface.S

  (** The oscillator behind each field. [Rtl_generator] uses it to route each top-level
      clock port to its field. [Board.Make] checks that every clock here is one of the
      board's [clocks] and is not the primary, and that the primary and these together
      cover all of [clocks]. *)
  val clocks : Clock.t t
end

(** For a board whose only oscillator is [primary_clock]. Contributes no ports, similar
    to [Peripheral.None]. *)
module No_other_clocks : Clocks = struct
  include Hardcaml.Interface.Empty

  let clocks = None
end

(** A fixed peripheral as one top-level port named [name], that is [width] bits wide.
    ['a t] is ['a], so on a concrete board [i.switches] is a signal.

    A board without the peripheral uses [Hardcaml.Interface.Empty], which contributes no
    port. A design written as a functor over [S] cannot assume either type, and uses the
    interface's [map] and [to_list] to reach the signal. *)
module Port (P : sig
    val name : string
    val width : int
  end) : Hardcaml.Interface.S with type 'a t = 'a = struct
  module Pre = struct
    type 'a t = 'a [@@deriving sexp_of]

    let port_names_and_widths = P.name, P.width
    let iter t ~f = f t
    let iter2 a b ~f = f a b
    let map t ~f = f t
    let map2 a b ~f = f a b
    let to_list t = [ t ]
  end

  include Pre
  include Hardcaml.Interface.Make (Pre)
end

(** The part of a board shared by [Basic] and [S]. Board authors write [Basic]. *)
module type Without_pins = sig
  (** {1 Identity} *)

  (** e.g., ["DE10-Lite"]. *)
  val name : string

  (** The full ordering code, e.g., ["10M50DAF484C7G"]. *)
  val device : string

  module Device : Device_intf.S

  (** {1 Clocks} *)

  (** Every oscillator wired to the FPGA. Each becomes a top-level port with a pin
      assignment and a create_clock in the .sdc, whether or not a design ends up using
      it. [Board.Make] checks that the list isn't empty and contains [primary_clock]. *)
  val clocks : Clock.t list

  val primary_clock : Clock.t

  (** The rest of [clocks], as named fields. Use [No_other_clocks] for a board with
      no other clock source. *)
  module Clocks : Clocks

  (** Groups of oscillators that share a time base. A clock in no group is a group of its
      own. [Constraints] writes the groups into the .sdc files as set_clock_groups
      -asynchronous, and paths between groups are not analysed.

      Separate crystals are separate groups even at the same nominal frequency, since
      they drift apart. Every board supported so far has only separate crystals, so its
      list is [\[\]]. Group two clocks only when they come from one source, e.g., if one
      oscillator is wired to two FPGA pins.

      A design must pass every signal that crosses between groups through
      [Utilities.synchronizer], or a FIFO built on it. Timing analysis does not cover
      that crossing and reports nothing if it fails.

      PLL outputs cannot go here. A design that crosses between a PLL domain and an
      oscillator other than the PLL's reference adds its own group through
      [Build_inputs.sdc]. See [Constraints.sdc].

      [Board.Make] checks that every clock named is in [clocks] and appears once. *)
  val related_clock_groups : Clock.t list list

  (** {1 Fixed peripherals}

      Each of these is a [Port] on a board if it  has the peripheral, and
      [Hardcaml.Interface.Empty] if it does not. Hardcaml has no zero-width signal,
      so an absent peripheral cannot be a zero-width port. Take the port name from the
      pin table:

      {[
        module Switches = Port (struct
            let name = (List.hd_exn Pin_table.switches).port
            let width = 10
          end)
      ]}

      [Board.Make] checks each is one of the two, and that the port is in [Pins.core]. *)

  module Switches : Hardcaml.Interface.S
  module Keys : Hardcaml.Interface.S

  (** The main LED bank, commonly LEDR on the DE series boards. *)
  module Leds : Hardcaml.Interface.S

  (** The number of seven-segment digits. Zero is allowed. The displays are a list with
      [\[@length\]]. A list of length zero means no seven segment displays. *)
  val num_seven_segment : int

  (** Whether each digit's decimal point is wired to the FPGA. If so, a display port is 8
      bits with the decimal point as the top bit. If not, the port is the 7 segments
      alone, and the [dp] a design sets on a [Seven_segment.t] goes nowhere. Many boards
      don't wire the DP, to save on pins. *)
  val seven_segment_decimal_point : bool

  (** {1 Polarity}

      [Rtl_generator] inverts active-low keys and displays, so designs and tests use
      active-high/positive logic only. *)

  val keys_active_low : bool
  val seven_segment_active_low : bool

  (** {1 Port names} *)

  (** The prefix for the display ports. Digit [n] is [seven_segment_port ^ n], e.g.,
      ["hex0"]. The result must match a [port] in the pin table, since [Constraints]
      assigns pins by name and Quartus ignores assignments to missing ports. [Board.Make]
      checks every digit against [Pins.core].

      The other fixed ports take their names from [Switches], [Keys] and [Leds], and the
      clocks from [Clock.port]. *)
  val seven_segment_port : string

  (** {1 Timing} *)

  (** The board's own timing constraints. [Constraints] merges them with the clocks, the
      peripherals' constraints and the design's, then sorts the result.

      In practice these are false paths on pins not worth analysing: mechanical inputs
      and outputs a person looks at. Without them the timing report fills with failures
      on switch and LED paths.

      Do not false-path every input and output. VGA and SDRAM pins are outputs too, and
      their timing matters. Build the lists from the board's pin groups, not by naming
      ports, so the constraint covers every display the board has:

      {[
        let sdc_constraints =
          [ Sdc.false_path_from_pins (Pin_table.switches @ Pin_table.keys)
          ; Sdc.false_path_to_pins (Pin_table.leds @ Pin_table.seven_segment)
          ]
        ;;
      ]} *)
  val sdc_constraints : Sdc.t list

  (** {1 Peripherals}

      Everything on the board aside from the switches, keys, LEDs and displays, e.g.,
      VGA and SDRAM on one board, HDMI and Ethernet on another. Use  [Peripheral.None]
      if the board doesn't have any.

      This is one slot, not a field per peripheral. A field for VGA would force every
      board without VGA to write [module Vga = Peripheral.None], and adding a peripheral
      would mean editing [Board.Make], [Constraints], [Rtl_generator] and
      [User_application].

      Keep [Peripherals.I] and [Peripherals.O] flat, one field per part. See
      [Peripheral] under "Bundle shape". *)
  module Peripherals : Peripheral.S

  (** {1 Quartus assignments} *)

  (** The name and value of each set_global_assignment the board needs, e.g.,
      [("ENABLE_BOOT_SEL_PIN", "OFF")]. Include quotes in the value where Quartus requires
      them: [("INTERNAL_FLASH_UPDATE_MODE", {|"SINGLE IMAGE WITH ERAM"|})].

      [Constraints.qsf] writes these alongside its own assignments and the design's from
      [Build_inputs]. It raises if two of those sources set one name to different
      values. *)
  val global_assignments : (string * string) list

  (** .qsf lines other than set_global_assignment, written verbatim after the global
      assignments and before the design's instance assignments, e.g.,
      ["set_instance_assignment -name FAST_OUTPUT_REGISTER ON -to ledr[*]"]. No board
      uses this yet. Tested on a DE10-Lite with registered LEDs, packed all 10 LED registers
      into their output pins.

      These lines are not checked. A global assignment written here skips the collision
      check, so put anything that fits in [global_assignments]. *)
  val raw_qsf_lines : string list

  (** {1 Messages} *)

  (** Rules for messages that every design on this board produces because of how the
      board is wired. Use [Message_policy.allow] with the reason each message is harmless
      on this board. The severity floor is set by the design, not the board.

      [Project.main] combines this with [Message_policy.always_allowed] and the design's
      own policy, so a design only lists the messages it caused itself. *)
  val message_policy : Message_policy.t
end

(** What a board author writes. *)
module type Basic = sig
  include Without_pins

  module Pins : sig
    (** The clock, switch, key, LED and seven-segment pins that every design gets.
        Peripheral pins come from [Peripherals], so enabling a peripheral always brings
        its pins into the .qsf. *)
    val core : Pin.t list
  end
end

(** A board after [Board.Make]. *)
module type S = sig
  include Without_pins

  (** [name] in lowercase with every character other than a letter or digit replaced by
      an underscore, e.g., ["de10_lite"] for ["DE10-Lite"]. The generated top level is
      named this plus ["_top"], and it is the default Quartus project name. A board's
      reference .qsf is test/reference/<sanitised_name>.qsf. *)
  val sanitised_name : string

  (** {1 Widths}

      The widths of [Switches], [Keys] and [Leds], or 0 when the board lacks one. Write
      [zero num_leds] in a design, not [zero 10]. *)

  val num_switches : int
  val num_keys : int
  val num_leds : int

  module Pins : sig
    val core : Pin.t list

    (** [core] and the pins of every peripheral. *)
    val all : Pin.t list

    (** [all] split by peripheral, for a readable .qsf. Empty groups are dropped. *)
    val groups : (string * Pin.t list) list
  end
end

(** Operations on a running board.

    A test written against [Board_sim] can later run against hardware without changes.
    [Board_sim] runs clock cycles. A hardware backend would sleep and talk to the board
    over JTAG.

    Everything here uses positive logic. [press] means the button is down, whatever level
    the pin is at, and [displays] returns characters, not segment patterns. *)
module type Runtime = sig
  type t

  (** Raises on a board without switches. [press] and [release] raise the same way on a
      board without keys. *)
  val set_switch : t -> int -> bool -> unit

  (** Sets every switch from a bit pattern. Switch 0 is the low bit. *)
  val set_switches : t -> int -> unit

  (** Presses key [index]. With [bounce], the pin chatters for that long before it
      settles, like a mechanical bouncing contact. [Utilities.With_domain.debounce] exists to filter
      this. The chatter happens during the next call that advances time, not inside
      [press]. *)
  val press : ?bounce:Time_ns.Span.t -> t -> int -> unit

  val release : ?bounce:Time_ns.Span.t -> t -> int -> unit

  (** Advances time. A simulation runs the equivalent number of clock cycles. Hardware
      would wait. *)
  val elapse : t -> Time_ns.Span.t -> unit

  (** Holds the design's clear high, then releases it, so the design starts again from its
      cleared state without reprogramming the board. On return, the design is out of reset. *)
  val reset : t -> unit

  val leds : t -> bool array

  (** The character on each display. [None] when the segments form no recognisable
      character, [Some ' '] when the display is blank. *)
  val displays : t -> char option array
end
