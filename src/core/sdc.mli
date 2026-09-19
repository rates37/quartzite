(* sdc.mli *)
open! Base

(** One timing constraint, as data rather than as a line of TCL.

    A variant rather than a string so that the things which have to agree are checked
    once here instead of in each caller's [printf]: a clock's name and its period, a
    delay and the clock it is measured against. It also lets a test assert that a
    constraint is present by matching on it, which a substring search only approximates.

    A board, a peripheral and a design all contribute these, and [Constraints] emits the
    combined list. *)

type t =
  | Create_clock of Clock.t
  (** Period comes from [Clock.period_ns], so frequency and constraint cannot
          disagree. *)
  | Derive_pll_clocks
  (** Declares the outputs of every PLL in the design. Without it a PLL-derived
          domain is not analysed at all, and the timing report says the design meets
          timing because it never checked. *)
  | Derive_clock_uncertainty
  | False_path_from_ports of string list (** get_ports patterns, to [all_registers]. *)
  | False_path_to_ports of string list (** get_ports patterns, from anything. *)
  | Input_delay of
      { clock : string
      ; min_ns : float
      ; max_ns : float
      ; ports : string list
      }
  | Output_delay of
      { clock : string
      ; min_ns : float
      ; max_ns : float
      ; ports : string list
      }
  | Multicycle of
      { from_ : string
      ; to_ : string
      ; setup : int
      ; hold : int
      }
  (** [from_] and [to_] are TCL collection expressions, e.g. ["[get_clocks clk50]"].
          [hold] is conventionally [setup - 1]. *)
  | Asynchronous_clock_groups of string list list
  (** One list of clock names per group. Paths within a group are analysed but paths
          between groups are not. *)
  | Raw of string
  (** The escape hatch, for a constraint no case covers yet. It is not the normal way
      to say anything above: a [Raw] that duplicates a case cannot be matched on,
      ordered, or checked. *)
[@@deriving sexp_of, equal]

(** The TCL for one constraint. Empty when the constraint says nothing, which is what a
    false path over no ports does. *)
val to_lines : t -> string list

(** False paths for a list of pins, via [Pin.port_patterns], so a bus becomes one entry
    rather than one per bit. An empty list gives a constraint that emits nothing. *)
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
    references them, and [Derive_clock_uncertainty] after [Derive_pll_clocks], since
    uncertainty is derived for the clocks that exist when it runs.

    Stable, so constraints of the same kind stay in the order they were given. [Raw]
    sorts last, since there is no way to know what it says. *)
val sort : t list -> t list

(** Which group a constraint belongs to, counting from 0: clock definitions, clock
    relationships, I/O delays, exceptions, then [Raw]. [sort] orders by this, and
    [Constraints] puts a blank line between one group and the next. *)
val group : t -> int
