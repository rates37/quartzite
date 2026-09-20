(* baseline.mli *)
open! Core

(** The numbers from a build, in a form that can be committed beside the design and
    compared against a later build.

    The absolute gates in {!Report} answer "is this good enough". They say nothing about a
    design that was at 218 MHz last week and is at 160 MHz today, which passes every
    absolute gate and is the change someone wants to hear about. A baseline is the last
    good build's figures written to a file, and [diff] is the comparison.

    The file holds the fitter's resource counts and one entry per clock, written as a sexp
    so a change to it reads as a diff in review. *)

type t =
  { resources : Report.resources
  ; timing : Report.timing list
  }
[@@deriving sexp, equal]

(** The figures of a compile worth keeping. Everything else in a report, the worst paths
    and the messages among them, describes one run and is not comparable. *)
val of_report : Report.t -> t

(** Reads a baseline file. Errors name the file, both for a missing one and for one whose
    contents are not a baseline. *)
val load : string -> t Or_error.t

(** Writes [t] to [file], one figure per line. Overwrites what is there. *)
val save : t -> file:string -> unit Or_error.t

(** 0.05, five per cent.

    Quartus 18.1 repeats its own numbers exactly for the same source at the same settings,
    so the tolerance is not there for run-to-run noise. It is there for the edits that
    accumulate between two baselines: an unrelated change moves the placement and Fmax
    with it, and a gate that fails on every one of those is turned off before it catches
    the drop worth catching. *)
val default_tolerance : float

(** What a figure is measured in, which is also how it is printed and whether the
    tolerance applies to it:

    - [Count], a resource count, is gated upwards: using more of the part is the
      regression.
    - [Megahertz] is gated downwards.
    - [Nanoseconds], the setup and hold slack of a clock, is printed and not gated. Slack
      at a clock that just closes is near zero, and a percentage of a number near zero is
      noise. Fmax carries the same fact in a unit where a percentage means something, and
      slack that has gone negative is {!Report.assert_meets_timing}'s question. *)
type quantity =
  | Count
  | Megahertz
  | Nanoseconds
[@@deriving sexp_of, equal]

(** One figure, in the baseline and in the new report. [None] on either side means the
    report carried no such figure: a clock the other build does not have, or a resource
    the fitter gave no number for.

    [regression] is set when a gated figure moved further than the tolerance allows, and
    says by how much. A gated figure that was in the baseline and is absent now is a
    regression as well, since the comparison can no longer be made: a clock that has
    disappeared from the report shows as one, on its Fmax. *)
type change =
  { figure : string (** "logic elements", or "clk50 fmax". *)
  ; quantity : quantity
  ; old_value : float option
  ; new_value : float option
  ; regression : string option
  }
[@@deriving sexp_of]

type comparison =
  { tolerance : float
  ; changes : change list
  }
[@@deriving sexp_of]

(** Every figure of [old_] against [new_], in report order: the six resources, then the
    clocks of the baseline, then any clock the new report added.

    [tolerance] is a fraction of the baseline figure, so 0.05 allows five per cent more
    logic elements and five per cent less Fmax. Errors for a negative tolerance, and for
    two builds whose fit reports give different capacities for the same resource, since a
    baseline taken on another part compares nothing. *)
val diff : old_:t -> new_:t -> tolerance:float -> comparison Or_error.t

(** The changes whose [regression] is set. *)
val regressions : comparison -> change list

(** A table of old, new and delta, one row per figure, with the tolerance and the
    regressions named underneath. Printed whether or not anything regressed: the numbers
    are what a build log is for. *)
val to_string_hum : comparison -> string

(** Raises if anything regressed, naming each figure, its two values and the tolerance. *)
val assert_no_regression : comparison -> unit
