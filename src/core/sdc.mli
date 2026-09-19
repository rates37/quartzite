(* sdc.mli *)
open! Base

(** One timing constraint, as data rather than as a line of TCL.

    A variant rather than a string so that the things which have to agree are checked
    once here instead of in each caller's [printf]: a clock's name and its period, a
    delay and the clock it is measured against. It also lets a test assert that a
    constraint is present by matching on it, which a substring search only approximates.

    A board, a peripheral and a design all contribute these, and [Constraints] emits the
    combined list. *)

(** What a timing exception applies to. Every SDC exception takes a collection on each
    of [-from], [-through] and [-to], and a port list is only the most common one. *)
module Collection : sig
  type t =
    | Ports of string list (** [get_ports] patterns, e.g. ["sw[*]"]. *)
    | Clocks of string list (** [get_clocks] names. *)
    | Registers (** [all_registers]. *)
    | Keepers of string list
    (** [get_keepers] patterns. A keeper is a register or an I/O port, so this is
            the one collection that reaches both ends of a path through the pins.
            Quartus has no [all_keepers]; ["*"] is how you name them all. *)
    | Cells of string list (** [get_cells] patterns, for a node inside the design. *)
    | Raw of string
    (** Any other TCL collection expression, emitted as written. ["*"] and
            [get_pins] go here. *)
  [@@deriving sexp_of, equal]

  (** The TCL for a collection. A list form is always braced, so a pattern containing
      [[*]] survives TCL substitution. *)
  val to_tcl : t -> string

  (** True for a list form with no entries, which would emit [get_ports {}]. Quartus
      warns about a collection matching nothing, so a constraint carrying one emits no
      line at all. *)
  val is_empty : t -> bool
end

type t =
  | Create_clock of Clock.t
  (** Period comes from [Clock.period_ns], so frequency and constraint cannot
          disagree. *)
  | Create_virtual_clock of
      { name : string
      ; period_ns : float
      }
  (** A clock with no port: the off-chip clock that an input delay on a
          source-synchronous interface is measured against. Nothing drives it and no
          path starts at it. *)
  | Create_generated_clock of
      { name : string
      ; source : Collection.t
      ; target : Collection.t
      ; multiply_by : int option
      ; divide_by : int option
      ; phase_degrees : float option
      ; invert : bool
      }
  (** A clock derived from another one at a point in the design, such as a clock
          forwarded back out of an output pin to a memory. [source] names where it comes
          from and [target] the node it appears at. *)
  | Derive_pll_clocks
  (** Declares the outputs of every PLL in the design. Without it a PLL-derived
          domain is not analysed at all, and the timing report says the design meets
          timing because it never checked. *)
  | Derive_clock_uncertainty
  | Input_delay of
      { clock : string
      ; min_ns : float
      ; max_ns : float
      ; ports : string list
      ; add_delay : bool
      }
  (** [add_delay] keeps a delay already declared on the same ports against another
          clock. Without it the second [set_input_delay] replaces the first, which is how
          a bus clocked from two sources ends up analysed against one of them. *)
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
      }
  (** A path excluded from analysis. An omitted clause is an omitted TCL option,
          which matches everything. *)
  | Multicycle of
      { from_ : Collection.t option
      ; to_ : Collection.t option
      ; through : Collection.t option
      ; setup : int
      ; hold : int
      }
  (** [hold] is conventionally [setup - 1]. Both are relative to the destination
          clock, since the emitted lines use [-end]. *)
  | Max_delay of
      { from_ : Collection.t option
      ; to_ : Collection.t option
      ; through : Collection.t option
      ; delay_ns : float
      }
  (** A bound in nanoseconds instead of in clock cycles, for a path a whole number
          of cycles does not describe: a clock-crossing handshake, or an asynchronous
          output with a settling requirement. *)
  | Min_delay of
      { from_ : Collection.t option
      ; to_ : Collection.t option
      ; through : Collection.t option
      ; delay_ns : float
      }
  | Asynchronous_clock_groups of string list list
  (** One list of clock names per group. Paths within a group are analysed but paths
          between groups are not. *)
  | Exclusive_clock_groups of string list list
  (** Clocks that reach the same logic but never at the same time, such as the two
          inputs of a clock mux. Analysis within a group continues; the difference from
          [Asynchronous_clock_groups] is that no clock-crossing synchroniser is implied
          between groups. *)
  | Raw of string
  (** The escape hatch, for a constraint no case covers yet. It is not the normal way
      to say anything above: a [Raw] that duplicates a case cannot be matched on,
      ordered, or checked. *)
[@@deriving sexp_of, equal]

(** The TCL for one constraint. Empty when the constraint says nothing: a delay over no
    ports, a clock group list with no groups, or an exception whose clauses are all
    absent or whose present clauses match nothing. *)
val to_lines : t -> string list

(** [False_path] with the clauses a caller gave. All three absent gives a constraint
    that emits nothing. *)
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

(** False paths for a list of pins, via [Pin.port_patterns], so a bus becomes one entry
    rather than one per bit. An empty list gives a constraint that emits nothing.

    These are the asynchronous ends of a board: [false_path_from_pins] for switches and
    buttons, which run to every register, and [false_path_to_pins] for LEDs and displays,
    which nothing on the board samples. Anything with a clock on it wants [false_path]
    and a pair of named collections. *)
val false_path_from_pins : Pin.t list -> t

val false_path_to_pins : Pin.t list -> t

(** One [Asynchronous_clock_groups] over [clocks]: the clocks of each list in [related]
    share a group, and every other clock gets a group of its own. Each group is emitted
    at the position of its first member in [clocks], and its members in [clocks] order,
    so the result does not depend on the order the groups were written in. A clock in
    [related] but not in [clocks] is dropped.

    Produces a constraint that emits nothing when [clocks] yields fewer than two groups.
    A clock in no group is related to every other clock, so one group covering everything
    constrains nothing.

    [related] is the board's [related_clock_groups]. [Board.check_related_clock_groups]
    is what rejects a list naming a clock the board does not have, or naming one
    twice. *)
val asynchronous_clock_groups : clocks:Clock.t list -> related:Clock.t list list -> t

(** Puts a list into the order a .sdc has to be read in: clocks before anything that
    references them, and within the clocks, [Create_generated_clock] after
    [Derive_pll_clocks] (which defines the PLL output a generated clock is usually
    derived from) and [Derive_clock_uncertainty] last, since uncertainty is derived for
    the clocks that exist when it runs.

    Stable, so constraints of the same kind stay in the order they were given. [Raw]
    sorts last, since there is no way to know what it says. *)
val sort : t list -> t list

(** Which group a constraint belongs to, counting from 0: clock definitions, clock
    relationships, I/O delays, exceptions, then [Raw]. [sort] orders by this, and
    [Constraints] puts a blank line between one group and the next. *)
val group : t -> int
