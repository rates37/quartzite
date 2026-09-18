(* pll.mli *)
open! Base

(** The altpll implementation of [Pll_intf.S], shared by the families that use that
    megafunction: MAX 10 and Cyclone IV here. *)

(** The family is a parameter because [intended_device_family] is the one thing in the
    megafunction's parameter list that differs. Taking it from [Family.t] means the string
    in the .qsf and the string the megafunction is given cannot be different.

    A device library applies this once, as its [Pll] module. Nothing outside one should: a
    PLL reached other than through [Device.Pll] is a PLL for whichever family the caller
    guessed. *)
module Make (_ : sig
    val family : Family.t
  end) : Pll_intf.S
