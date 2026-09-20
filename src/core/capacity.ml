(* capacity.ml *)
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

let none =
  { logic_elements = 0
  ; registers = 0
  ; memory_bits = 0
  ; multipliers = 0
  ; pins = 0
  ; plls = 0
  }
;;
