(* part.mli *)
open! Base

(** The things that vary between Cyclone IV E parts rather than across the whole family.

    Cyclone IV E devices share a PLL, a set of synthesis attributes and M9K block RAM, and
    none of them has an on-die ADC or user flash. The number of M9Ks differs from part to
    part, so it lives here, and [Device.Make] turns one of these into a
    [Device_intf.S]. *)

type t =
  { name : string
    (** The part number at the start of the ordering code, e.g. "EP4CE115" in
          "EP4CE115F29C7". *)
  ; block_ram_blocks : int
    (** M9K blocks. The EP4CE115 has 432, which a fit report for that part confirms by
          giving memory usage out of 3,981,312 bits, 432 times the 9216 bits of an M9K. *)
  ; jtag_idcode : int
    (** The JTAG IDCODE, as jtagconfig and bin64/pgm_parts.txt give it. [0x020F70DD] for
          the EP4CE115, a code it shares with the EP3C120 and the 10CL120. *)
  }
[@@deriving sexp_of, compare, equal]

(** The part on the DE2-115. *)
val ep4ce115 : t
