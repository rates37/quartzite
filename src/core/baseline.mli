open! Core

type t =
  { resources : Report.resources
  ; timing : Report.timing list
  }
[@@deriving sexp, equal]

val of_report : Report.t -> t
val load : string -> t Or_error.t
val save : t -> file:string -> unit Or_error.t
val default_tolerance : float

type quantity =
  | Count
  | Megahertz
  | Nanoseconds
[@@deriving sexp_of, equal]

type change =
  { figure : string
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

val diff : old_:t -> new_:t -> tolerance:float -> comparison Or_error.t
val regressions : comparison -> change list
val to_string_hum : comparison -> string
val assert_no_regression : comparison -> unit
