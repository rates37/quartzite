(* pll.mli *)
open! Base

(** The altpll implementation of [Pll_intf.S], shared by the families that use that
    megafunction: MAX 10 and Cyclone IV here. *)

(** The family is a parameter because [intended_device_family] is the one thing in the
    megafunction's parameter list that differs. Taking it from [Family.t] means the string
    in the .qsf and the string the megafunction is given cannot be different.

    The attributes are a parameter because each output domain comes back with its reset
    synchroniser already built, and that chain carries [preserve] and [dont_merge]. Core
    names no device, so the device library passes its own [Attribute] in.

    A device library applies this once, as its [Pll] module. Nothing outside one should: a
    PLL reached other than through [Device.Pll] is a PLL for whichever family the caller
    guessed. *)
module Make (_ : sig
    val family : Family.t

    module Attribute : Attribute_intf.S
  end) : Pll_intf.S
