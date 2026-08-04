(* block_ram.ml *)
open! Base

type t =
  | M512
  | M4k
  | M9k
  | M10k
  | M20k
  | M144k
[@@deriving sexp_of, compare, equal, enumerate]

let to_string = function
  | M512 -> "M512"
  | M4k -> "M4K"
  | M9k -> "M9K"
  | M10k -> "M10K"
  | M20k -> "M20K"
  | M144k -> "M144K"
;;

let bits = function
  | M512 -> 512
  | M4k -> 4096
  | M9k -> 9216
  | M10k -> 10240
  | M20k -> 20480
  | M144k -> 147456
;;
