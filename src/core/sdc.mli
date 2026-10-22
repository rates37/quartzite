open! Base

(** One timing constraintas data (not tcl).

    A variant keeps the values that have to agree together in one place: a clock's name and
    period, a delay and the clock it is measured against.

    A board, its peripherals and a design all contribute constraints, and [Constraints]
    emits the combined list. *)

(** What a timing exception applies to. Every SDC exception takes a collection on each of
    [-from], [-through] and [-to]. A port list is the most common one. *)
module Collection : sig
  type t =
    | Ports of string list (** [get_ports] patterns, e.g., ["sw[*]"]. *)
    | Clocks of string list (** [get_clocks] names. *)
    | Registers (** [all_registers]. *)
    | Keepers of string list
    (** [get_keepers] patterns. A keeper is a register or an I/O port, so this is the one
        collection that covers both ends of a path through the pins. Quartus has no
        [all_keepers], so ["*"] names them all. *)
    | Cells of string list (** [get_cells] patterns, for a node inside the design. *)
    | Raw of string
    (** Any other TCL collection expression, emitted as written. ["*"] and [get_pins] go
        here. *)
  [@@deriving sexp_of, equal]

  (** The TCL for a collection. A list form is always braced, so a pattern containing [[*]]
      survives TCL substitution. *)
  val to_tcl : t -> string

  (** True for a list form with no entries, which would emit [get_ports {}]. *)
  val is_empty : t -> bool
end

type t =
  | Create_clock of Clock.t
  (** The period comes from [Clock.period_ns], meaning the frequency and the constraint
      never disagree. *)
  | Create_virtual_clock of
      { name : string
      ; period_ns : float
      }
  (** A clock with no port: the off-chip clock an input delay on a source-synchronous
      interface is measured against. Nothing drives it and no path starts at it. *)
  | Create_generated_clock of
      { name : string
      ; source : Collection.t
      ; target : Collection.t
      ; multiply_by : int option
      ; divide_by : int option
      ; phase_degrees : float option
      ; invert : bool
      }
  (** A clock derived from another one at a point in the design, e.g., a clock forwarded
      out of an output pin to a memory. [source] is where it comes from and [target] is
      the node it appears at. *)
  | Derive_pll_clocks (** Declares the outputs of every PLL in the design. *)
  | Derive_clock_uncertainty
  | Input_delay of
      { clock : string
      ; min_ns : float
      ; max_ns : float
      ; ports : string list
      ; add_delay : bool
      }
  (** [add_delay] keeps a delay already declared on the same ports against another
      clock. Without it, the second set_input_delay replaces the first, and a bus
      clocked from two sources is analysed against one of them. *)
  | Output_delay of
      { clock : string
      ; min_ns : float
      ; max_ns : float
      ; ports : string list
      ; add_delay : bool
      }
  | False_path of
      { from_ : Collection.t option
      ; to_ : Collection.t option
      ; through : Collection.t option
      } (** A path excluded from analysis. *)
  | Multicycle of
      { from_ : Collection.t option
      ; to_ : Collection.t option
      ; through : Collection.t option
      ; setup : int
      ; hold : int
      }
  (** [hold] is conventionally [setup - 1]. Both count against the destination clock,
      since the emitted lines use [-end]. *)
  | Max_delay of
      { from_ : Collection.t option
      ; to_ : Collection.t option
      ; through : Collection.t option
      ; delay_ns : float
      }
  (** A bound in nanoseconds instead of clock cycles, for a path a whole number of
      cycles does not describe, e.g., a clock-crossing handshake, or an asynchronous
      output with a settling requirement. *)
  | Min_delay of
      { from_ : Collection.t option
      ; to_ : Collection.t option
      ; through : Collection.t option
      ; delay_ns : float
      }
  | Asynchronous_clock_groups of string list list
  (** One list of clock names per group. Paths within a group are analysed, paths
      between groups are not. *)
  | Exclusive_clock_groups of string list list
  (** Clocks that reach the same logic but never at the same time, e.g., the two inputs
      of a clock mux. Analysis within a group continues. Unlike
      [Asynchronous_clock_groups] this implies no synchroniser between groups. *)
  | Raw of string
  (** An escape hatch for a constraint no case covers yet. A [Raw] that duplicates a
      case cannot be matched on, ordered or checked. *)
[@@deriving sexp_of, equal]

(** The TCL for one constraint. *)
val to_lines : t -> string list

(** [False_path] with the clauses given *)
val false_path
  :  ?from_:Collection.t
  -> ?to_:Collection.t
  -> ?through:Collection.t
  -> unit
  -> t

val multicycle
  :  ?from_:Collection.t
  -> ?to_:Collection.t
  -> ?through:Collection.t
  -> setup:int
  -> hold:int
  -> unit
  -> t

val max_delay
  :  ?from_:Collection.t
  -> ?to_:Collection.t
  -> ?through:Collection.t
  -> delay_ns:float
  -> unit
  -> t

val min_delay
  :  ?from_:Collection.t
  -> ?to_:Collection.t
  -> ?through:Collection.t
  -> delay_ns:float
  -> unit
  -> t

(** False paths for a list of pins, through [Pin.port_patterns]. So a bus becomes one
    entry instead of one per bit.

    These cover the asynchronous ends of a board: [false_path_from_pins] for switches and
    buttons, which reach every register, and [false_path_to_pins] for LEDs and displays,
    which nothing on the board samples. For anything with a clock on it, use [false_path]
    with named collections. *)
val false_path_from_pins : Pin.t list -> t

val false_path_to_pins : Pin.t list -> t

(** One [Asynchronous_clock_groups] over [clocks]. The clocks of each list in [related]
    share a group, and every other clock gets its own group. Each group appears at the
    position of its first member in [clocks], with its members in [clocks] order, so the
    result does not depend on the order the groups were written in. A clock in [related] but
    not in [clocks] is dropped.

    Emits nothing when [clocks] produces fewer than two groups.

    [related] is the board's [related_clock_groups].
    [Board.check_related_clock_groups] rejects a list naming a clock the board does not
    have, or naming one twice. *)
val asynchronous_clock_groups : clocks:Clock.t list -> related:Clock.t list list -> t

(** The name of the clock [t] creates, for [Create_clock], [Create_virtual_clock] and
    [Create_generated_clock]. [None] for every other constraint. *)
val created_clock : t -> string option

(** [t] with the ports and clocks a design's top level does not have taken out of it, or
    [None] when it would then constrain nothing.

    [ports_gone pattern] is true for a [get_ports] pattern, e.g., ["sw\[*\]"], that doesn't
    name a port of the top level. [clocks_gone name] is true for a clock that is not created.
    A clock group list left with fewer than two groups is dropped. A [Raw] constraint is
    kept as written. *)
val without_ports
  :  t
  -> ports_gone:(string -> bool)
  -> clocks_gone:(string -> bool)
  -> t option

(** Puts a list into the order a .sdc has to be read in: clocks before anything that
    references them, [Create_generated_clock] after [Derive_pll_clocks] since a generated
    clock is usually derived from a PLL output, and [Derive_clock_uncertainty] last since
    uncertainty is derived for the clocks that exist when it runs.

    Stable, so constraints of the same kind keep the order they were given in. [Raw] sorts
    last, since its contents are unknown. *)
val sort : t list -> t list

(** The group a constraint belongs to, counting from 0: clock definitions, clock
    relationships, I/O delays, exceptions, then [Raw]. *)
val group : t -> int

(** False paths from altera_reserved_tdi and altera_reserved_tms and to
    altera_reserved_tdo, the device's JTAG pins. A design with an SLD node, such as
    [Jtag_master] or a [Probe], brings them into timing analysis, which reports them
    unconstrained otherwise. The pins connect to the dedicated JTAG block so their timing
    is set by the cable and the TCK rate the JTAG server picks. *)
val jtag_pin_false_paths : t list
