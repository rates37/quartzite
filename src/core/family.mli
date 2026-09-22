open! Base

type t =
  | Max_10
  | Cyclone_iv_e
  | Cyclone_iv_gx
  | Cyclone_10_lp
  | Cyclone_v
[@@deriving sexp_of, compare, equal, enumerate]

val to_string : t -> string
val simulation_library : t -> string
val of_string : string -> t Or_error.t
