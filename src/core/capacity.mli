(* capacity.mli *)
open! Base

(** How much of each resource a part has, and the shape of a budget measured against it.

    These are the six resources a Quartus fitter summary counts a compile out of, in the
    same units, so a declared capacity and a fit report can be compared directly:
    [Device_intf.S.capacity] holds one of these, [Report.resources] carries the
    denominators the fitter printed, and [Report.assert_capacity_matches] checks the two
    against each other.

    A field of zero means no number rather than a capacity of nothing. A device with no
    figure for a resource leaves it zero, and [Report.assert_fits_within] reads a zero as
    "no budget for this one". *)

type t =
  { logic_elements : int
    (** Whatever the family calls its basic logic unit, matching [Report.resources]:
          logic elements on MAX 10 and Cyclone IV, ALMs on a family that counts those. *)
  ; registers : int
    (** Dedicated logic registers. One per logic element on the families here, so it
          repeats [logic_elements]. A fit report gives no denominator for its "Total
          registers" row, so this one is never confirmed against a compile. *)
  ; memory_bits : int (** Every bit of block RAM, parity included. *)
  ; multipliers : int
    (** Embedded multiplier 9-bit elements, which is the unit the fitter counts. An
          18x18 multiplier is two of them. *)
  ; pins : int (** Package pins that can carry a signal. Per package, not per die. *)
  ; plls : int
  }
[@@deriving sexp_of, compare, equal]

(** Every field zero: no budget, or nothing declared. *)
val none : t
