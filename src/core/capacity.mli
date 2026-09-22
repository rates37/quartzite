open! Base

type t =
  { logic_elements : int
  ; registers : int
  ; memory_bits : int
  ; multipliers : int
  ; pins : int
  ; plls : int
  }
[@@deriving sexp_of, compare, equal]

val none : t
