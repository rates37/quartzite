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

(** The board's oscillators other than the primary one, named.

    A design reaches these through [User_application.I.other_clocks], so the field names
    here are what a design types: [i.other_clocks.adc] rather than an index into
    [clocks]. [clocks] below pairs each field with the [Clock.t] it carries, which is how
    [Rtl_generator] works out which top-level port to route where. A board with only one
    oscillator uses [No_other_clocks].

    The primary clock is deliberately not in here. It's what [clear] is synchronised to
    and what [Board_sim.elapse] counts so it stays a field of its own.

    PLL outputs are not clocks in this sense. They're signals the design can produce, not
    ports the board drives. *)
module type Clocks = sig
  include Hardcaml.Interface.S

  (** Which oscillator each field carries. Every clock here must be one of the board's
      [clocks] and must not be the primary. [Board.Make] checks that, and checks that
      between them, the primary and these cover every clock the board declares. *)
  val clocks : Clock.t t
end

(** For a board whose only oscillator is [primary_clock]. Contributes no ports, similar
    to [Peripheral.None]. *)
module No_other_clocks : Clocks = struct
  include Hardcaml.Interface.Empty

  let clocks = None
end

(** A fixed peripheral the board has: one top-level port called [name], [width] bits wide.
    Its ['a t] is ['a], so a design for a concrete board reads [i.switches] as a signal.

    A board without the peripheral uses [Hardcaml.Interface.Empty] in its place, which
    contributes no port. A design written as a functor over [S] sees neither type, and
    reaches the signal through the interface's [map] and [to_list]. *)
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

(** The parts of a board that are the same whether or not the pin lists have been filled
    in. Don't write this directly. See [Basic] and [S] below. *)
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

  (** Every one of [clocks] becomes a top-level port with a pin assignment and a
      [create_clock] in the .sdc, whether or not a design reads it. *)

  val primary_clock : Clock.t

  (** The rest of [clocks], under names a design can type. [No_other_clocks] for a board
      that has none. *)
  module Clocks : Clocks

  (** Which oscillators share a time base. Each list is one group, and a clock named in
      no list is a group of its own. [Constraints] turns this and [clocks] into the
      .sdc's [set_clock_groups -asynchronous], so paths between two groups are not
      analysed.

      [\[\]] is the right answer for a board whose oscillators are separate crystals,
      which is every board supported so far. Two crystals of the same nominal frequency
      still drift apart, so analysing a path between them reports a result about a phase
      relationship that does not exist.

      A design crossing from one group to another must resynchronise every signal it
      carries over with [Utilities.synchronizer], or with a FIFO built on it. Nothing
      analyses that crossing, so nothing will report it going wrong.

      Group two clocks only where they are genuinely one time base: the same oscillator
      reaching the FPGA twice, for instance. PLL outputs cannot go here, being signals a
      design produces rather than clocks the board declares. A design that crosses
      between a PLL domain and an oscillator other than the PLL's reference contributes
      its own group through [Build_inputs.sdc]. See [Constraints.sdc].

      [Board.Make] checks that every clock named is one of [clocks] and is named once. *)
  val related_clock_groups : Clock.t list list

  (** {1 Fixed peripherals}

      Each is [Port] for a board that has it, or [Hardcaml.Interface.Empty] for one that
      does not. A board has no zero-width port to stand for an absent peripheral, because
      Hardcaml has no zero-width signal. [Board.Make] checks each is one of the two, and
      that the port is in the pin table. The port name is taken from the pin table, as in
      [Port (struct let name = (List.hd_exn Pin_table.switches).port let width = 10 end)]. *)

  module Switches : Hardcaml.Interface.S
  module Keys : Hardcaml.Interface.S

  (** The main LED bank (LEDR on the DE boards). *)
  module Leds : Hardcaml.Interface.S

  (** Seven-segment digits. The one count where zero is meaningful: the displays are a
      list carrying [\[@length\]], and a zero-length list contributes no ports rather than
      a zero-width one. A board with no displays writes 0 here. *)
  val num_seven_segment : int

  (** Whether each digit's decimal point is wired to the FPGA. With it, a display port is
      eight bits with the decimal point on top. Without it, the port is the seven
      segments alone, and the [dp] a design drives on a [Seven_segment.t] reaches no 
      pin. *)
  val seven_segment_decimal_point : bool

  (** {1 Polarity. Varies by board, and users should never see it.} *)

  val keys_active_low : bool
  val seven_segment_active_low : bool

  (** {1 RTL port names}

      What the generated top level calls its displays. The digits have to match the
      [port] values in the pin table, because [Constraints] assigns pins by name and
      Quartus ignores an assignment to a port that doesn't exist. [Board.Make] checks each
      against [Pins.core].

      The other fixed ports are named by [Switches], [Keys] and [Leds], and the clocks by
      [Clock.port]. *)

  (** Digits are [seven_segment_port ^ index]: "hex0", "hex1", and so on. *)
  val seven_segment_port : string

  (** {1 Timing} *)

  (** The board's own timing constraints. [Constraints] emits these together with the
      clocks above, whatever a peripheral or a design adds, and sorts the result.

      In practice these are the false paths: pins there is no point analysing, being
      mechanical inputs and things a human looks at. Without them the timing report fills
      up with meaningless I/O failures on switches and LEDs.

      Deliberately not "all inputs" and "all outputs". VGA and SDRAM pins are outputs,
      but false-pathing those would discard important anaylsis results. Build the lists out of
      the board's own pin groups rather than naming ports by hand, so a board with eight
      displays covers all eight without any modification needed:

      {[
        let sdc_constraints =
          [ Sdc.false_path_from_pins (Pin_table.switches @ Pin_table.keys)
          ; Sdc.false_path_to_pins (Pin_table.leds @ Pin_table.seven_segment)
          ]
        ;;
      ]} *)
  val sdc_constraints : Sdc.t list

  (** {1 Peripherals}

      Everything the board has beyond the switches, keys, LEDs and displays listed above.
      E.g., One board may have VGA and SDRAM, while another has HDMI and Ethernet, a third
      might have none. A board with none says [Peripheral.None].

      Deliberately a single slot, not a field per peripheral. Named fields would mean
      this signature deciding the board's behalf which peripherals exist. E.g., VGA is on
      the DE10-Lite and the DE2-115 but not on most newer boards. A slot for it would
      force every board without one to write [module Vga = Peripheral.None] just to
      compile. It would also mean nothing in core could be added or removed without
      editing [Board.Make], [Constraints], [Rtl_generator] and [User_application] together.

      With one slot, a board composes whatever it has into a single interface, and adding
      a peripheral to a board touches only that board. Nothing in core knows the name of
      any peripheral. *)
  module Peripherals : Peripheral.S

  (** {1 Quartus global assignments specific to this board or device} *)

  (** Name and value for each [set_global_assignment] the board needs, e.g.
      [[ "ENABLE_BOOT_SEL_PIN", "OFF" ]]. Quotes belong in the value where Quartus
      requires them, as in [[ "INTERNAL_FLASH_UPDATE_MODE", {|"SINGLE IMAGE WITH ERAM"|} ]].

      [Constraints.qsf] renders these the same way it renders its own assignments and
      those a design contributes through [Build_inputs], and raises if two of the three
      set one name to different values. *)
  val global_assignments : (string * string) list

  (** .qsf lines that are not [set_global_assignment], for something the field above
      cannot express. Emitted verbatim after it.

      Nothing checks these. A line here that sets a global assignment is invisible to the
      collision check, so use [global_assignments] for anything that fits it. No board
      needs this today. *)
  val raw_qsf_lines : string list

  (** {1 Warnings} *)

  (** What to do about the messages every design on this board produces, because of how
      the board is wired rather than because of anything a design does.

      [Project.main] combines this with [Message_policy.always_allowed] and the design's
      own policy, so a design says only what it causes itself. A board's rules are
      [Message_policy.allow] with the reason the message is acceptable on this board; the
      severity floor belongs to the design rather than to the board. *)
  val message_policy : Message_policy.t
end

(** What a board author writes. *)
module type Basic = sig
  include Without_pins

  module Pins : sig
    (** Clocks, switches, keys, LEDs and seven-segment: what every design gets.

        Peripheral pins are not listed here. They come from the peripherals
        themselves, so turning a peripheral on can't leave its pins out of the .qsf. *)
    val core : Pin.t list
  end
end

(** A board once [Board.Make] has finished with it. *)
module type S = sig
  include Without_pins

  (** [name] lowercased, with anything but a letter or digit replaced by an underscore:
      "de10_lite" for "DE10-Lite". The generated top level is this plus "_top", the default
      Quartus project name is this, and a board's vendored reference .qsf is
      test/reference/<this>.qsf. *)
  val sanitised_name : string

  (** The widths of [Switches], [Keys] and [Leds], 0 for one the board lacks. A design
      says [zero num_leds] rather than [zero 10]. *)

  val num_switches : int
  val num_keys : int
  val num_leds : int

  module Pins : sig
    val core : Pin.t list

    (** [core] plus the pins of every peripheral. *)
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

  (** Raises on a board without switches. [press] and [release] raise the same way on a
      board without keys. *)
  val set_switch : t -> int -> bool -> unit

  (** Sets every switch at once from a bit pattern, switch 0 being the low bit. *)
  val set_switches : t -> int -> unit

  (** Presses key [index]. With [bounce], the pin chatters for that long before settling,
      like a mechanical contact does and [Utilities.debounce] absorbs. The chatter is
      applied by the next call that lets time pass, not by [press] itself.

      A backend driving real hardware ignores [bounce]: the contact bounces on its own. *)
  val press : ?bounce:Time_ns.Span.t -> t -> int -> unit

  val release : ?bounce:Time_ns.Span.t -> t -> int -> unit

  (** Lets time pass. A simulation runs the equivalent number of clock cycles. Hardware
      would actually wait. *)
  val elapse : t -> Time_ns.Span.t -> unit

  val leds : t -> bool array

  (** What each display is showing, decoded back to a character. [None] means the segments
      spell nothing recognisable, and [Some ' '] means the display is blank. *)
  val displays : t -> char option array
end
