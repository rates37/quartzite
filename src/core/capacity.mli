open! Base

(** The resources a part has, or a budget measured against them.

    The fields are the six resources a Quartus fitter summary reports.
    [Device_intf.S.capacity] is the part's totals, [Report.resources] is the totals
    the fitter printed, and [Report.assert_capacity_matches] compares the two.

    A zero field means no number is given. [Report.assert_fits_within] applies no limit
    to a zero. *)

type t =
  { logic_elements : int
    (** The family's basic logic unit. *)
  ; registers : int
    (** Dedicated logic registers, one per logic element typically. *)
  ; memory_bits : int (** All block RAM bits, including parity. *)
  ; multipliers : int
    (** Embedded 9-bit multiplier elements. *)
  ; pins : int (** Package pins that can carry a signal. Depends on the package. *)
  ; plls : int
  }
[@@deriving sexp_of, compare, equal]

(** Every field zero. *)
val none : t
