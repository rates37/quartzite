open! Base

(** What differs between Cyclone IV E parts.

    Every Cyclone IV E part has the same PLL, synthesis attributes and M9K block RAM, and
    none has an on-die ADC or user flash. The M9K count differs, so it is here.
    [Device.Make] turns one of these into a [Device_intf.S]. *)

type t =
  { name : string
    (** The part number at the start of the ordering code, e.g., "EP4CE115" in
        "EP4CE115F29C7". *)
  ; block_ram_blocks : int
    (** M9K blocks. The EP4CE115 has 432. A fit report confirms it: memory usage is out of
        3,981,312 bits, 432 times the 9216 bits of an M9K. *)
  ; logic_elements : int
    (** Logic elements, 114,480 on the EP4CE115. [Device.Make] also uses it as the register
        count, since a Cyclone IV E logic element has one register. *)
  ; multiplier_elements : int
    (** Embedded 9-bit multiplier elements, 532 on the EP4CE115 (266 18x18 multipliers often
        quoted). *)
  ; plls : int
  ; jtag_idcode : int
    (** The JTAG IDCODE, as jtagconfig and bin64/pgm_parts.txt give it. [0x020F70DD] for the
        EP4CE115, shared with the EP3C120 and the 10CL120. *)
  }
[@@deriving sexp_of, compare, equal]

(** The part on the DE2-115. *)
val ep4ce115 : t
