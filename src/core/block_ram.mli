(* block_ram.mli *)
open! Base

(** A family's dedicated embedded memory block.

    The name and the capacity aren't independent facts (an M9K is 9216 bits by
    definition).

    For the families we currently target: MAX 10, Cyclone IV E, Cyclone IV GX and
    Cyclone 10 LP all use [M9k], and [M10k] is Cyclone V and Arria V. [M512], [M4k]
    and [M144k] are for older or larger parts and are here for completeness and possibly
    future support. *)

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

(** The port widths one block can be configured as, and the depth it reaches at each,
    widest first. An M9K is 256 words of 36 bits, 512 of 18, and so on down to 8192 of
    one.

    A configuration a wider one already dominates is left out. An M9K also has a 32-bit
    mode, but it reaches the same 256 words as the 36-bit mode, so nothing that picks a
    configuration would ever choose it. These pairs are what decides how many blocks a
    memory of a given shape costs: see [Memory.blocks_used]. *)
val configurations : t -> (int * int) list
