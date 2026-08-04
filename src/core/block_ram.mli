(* block_ram.mli *)
open! Base

(** A family's dedicated embedded memory block.

    The name and the capacity aren't independent facts (an M9K is 9216 bits by
    definition), so they live in one value rather than as a separate string and int that
    could disagree.

    For the families we target: MAX 10, Cyclone IV E, Cyclone IV GX and Cyclone 10 LP all
    use [M9k], and [M10k] is Cyclone V and Arria V. [M512], [M4k] and [M144k] are for
    older or larger parts and are here for completeness. *)

type t =
  | M512
  | M4k
  | M9k
  | M10k
  | M20k
  | M144k
[@@deriving sexp_of, compare, equal, enumerate]

(** Quartus' name for the block, e.g. "M9K". This is the string a ramstyle attribute
    takes. *)
val to_string : t -> string

(** Capacity of one block in bits, including parity, which is the number in the name. An
    M9K holds 8192 data bits plus 1024 parity bits. *)
val bits : t -> int
