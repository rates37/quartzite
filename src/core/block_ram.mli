open! Base

(** The dedicated memory block of a device family.

    MAX 10, Cyclone IV E, Cyclone IV GX and Cyclone 10 LP use the M9K. Cyclone V and
    Arria V use the M10K. The M512, M4K, M20K and M144K belong to older or larger families
    with no supported device here yet. *)

type t =
  | M512
  | M4k
  | M9k
  | M10k
  | M20k
  | M144k
[@@deriving sexp_of, compare, equal, enumerate]

(** The Quartus name for the block, for example ["M9K"]. A ramstyle attribute takes this
    string to infer the block ram. *)
val to_string : t -> string

(** The capacity of one block in bits, parity bits included. This is the number in the
    name. E.g., an M9K holds 8192 data bits and 1024 parity bits. *)
val bits : t -> int

(** The [(width, depth)] shapes one block can be configured as ordered widest first. An
    M9K is 256 words of 36 bits, 512 words of 18 bits, and so on down to 8192 words of
    1 bit.

    A shape with the same depth as a wider one is left out. The M9K 32-bit mode is 256
    words deep, the same as the 36-bit mode, so it would never be the cheaper choice.
    [Memory.blocks_used] uses these shapes to count the blocks a memory needs. *)
val configurations : t -> (int * int) list
