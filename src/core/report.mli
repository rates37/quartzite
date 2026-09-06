(* report.mli *)
open! Core

(** Reads what Quartus wrote about a compile, so a build can be checked rather than just
    watched.

    Quartus reports everything in the same ASCII table format, so there's one table parser
    here and the rest is looking up rows in it. *)

type t

(** Normalised, because families don't agree on names. Cyclone IV counts logic elements
    and Cyclone V counts ALMs; whatever the report calls it ends up in
    [logic_elements]. *)
type resources =
  { logic_elements : int
  ; registers : int
  ; memory_bits : int
  ; multipliers : int
  ; pins : int
  ; plls : int
  }
[@@deriving sexp_of, equal]

type timing =
  { clock : string
  ; fmax_mhz : float
  ; restricted_fmax_mhz : float
    (** Fmax with device limits applied. This is the honest number: plain [fmax_mhz] can
          claim a speed the part isn't rated for. *)
  ; setup_slack_ns : float
    (** The worst across every corner in the report, not just the slow one. *)
  ; hold_slack_ns : float
    (** Likewise. Hold violations usually show up at the fast corner, so checking the
          slow model alone would miss them. *)
  }
[@@deriving sexp_of, equal]

(** Reads the .sta.rpt and .fit.rpt out of a Quartus output_files directory. *)
val of_output_dir : string -> t Or_error.t

(** For testing a parser change against a report you already have. *)
val of_strings : timing:string -> fitter:string -> t Or_error.t

val resources : t -> resources

(** One entry per clock. Empty if the design has no clocked logic. *)
val timing : t -> timing list

(** Anything the timing analyser did not check, as "property (setup n, hold n)".

    Worth looking at even when timing passes. An unconstrained path isn't analysed at all,
    so a design can report timing closure while most of it was never examined. *)
val unconstrained_paths : t -> string list

val critical_warnings : t -> string list

(** Raises if any clock has negative setup or hold slack, naming the clock and which. *)
val assert_meets_timing : t -> unit

(** Raises if the design used more of anything than [budget] allows. A field of zero in
    [budget] means "don't care" rather than "must be zero". *)
val assert_fits_within : t -> resources -> unit

val to_string_hum : t -> string
