open! Core

(** The numbers from a build, in a form to commit beside the design and compare a later
    build against.

    The absolute gates in [Report] answer whether a build is good enough. A baseline
    holds the last good build's figures, and [diff] is the comparison.

    The file holds the fitter's resource counts and one entry per clock, as a sexp, so a
    change to it reads as a diff in review. Write one with
    [quartzite report -dir DIR -save-baseline FILE]. *)

type t =
  { resources : Report.resources
  ; timing : Report.timing list
  }
[@@deriving sexp, equal]

(** The figures of a compile worth keeping. *)
val of_report : Report.t -> t

(** Reads a baseline file. *)
val load : string -> t Or_error.t

(** Writes [t] to [file], overwrites what is there. *)
val save : t -> file:string -> unit Or_error.t

(** 0.05, five per cent.

    Quartus 18.1 repeats its own numbers exactly for the same source at the same settings,
    so the tolerance is not for run-to-run noise. *)
val default_tolerance : float

(** What a figure is measured in, which sets how it prints and whether the tolerance applies:

    - [Count], a resource count, is gated upwards. Using more of the part is the
      regression.
    - [Megahertz] is gated downwards.
    - [Nanoseconds], the setup and hold slack of a clock, prints and is not gated. Slack on
      a clock that just closes is near zero, and a percentage of a number near zero is
      noise. *)
type quantity =
  | Count
  | Megahertz
  | Nanoseconds
[@@deriving sexp_of, equal]

(** One figure, in the baseline and in the new report. [None] on either side means that
    report had no such figure: a clock the other build does not have, or a resource the
    fitter gave no number for.

    [regression] is set when a gated figure moved further than the tolerance allows, and says
    by how much. A gated figure that was in the baseline and is absent now is also a
    regression, since the comparison can no longer be made. A clock that has disappeared from
    the report shows up this way on its Fmax. *)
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

(** Every figure of [old_] against [new_], in report order: the resources, then the
    baseline's clocks, then any clock the new report added.

    [tolerance] is a fraction of the baseline figure, so 0.05 allows five per cent more logic
    elements and five per cent less Fmax. Errors on a negative tolerance, and on two builds
    whose fit reports give different capacities for one resource, since a baseline from
    another part compares nothing. *)
val diff : old_:t -> new_:t -> tolerance:float -> comparison Or_error.t

(** The changes whose [regression] is set. *)
val regressions : comparison -> change list

(** A table of old, new and delta, one row per figure, with the tolerance and the regressions
    named underneath. Printed whether or not anything regressed, since the numbers are what a
    build log is for. *)
val to_string_hum : comparison -> string

(** Raises if anything regressed, naming each figure, its two values and the tolerance. *)
val assert_no_regression : comparison -> unit
