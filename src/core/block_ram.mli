open! Base

type t =
  | M512
  | M4k
  | M9k
  | M10k
  | M20k
  | M144k
[@@deriving sexp_of, compare, equal, enumerate]

val to_string : t -> string
val bits : t -> int
val configurations : t -> (int * int) list
