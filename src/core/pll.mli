open! Base

(** The altpll implementation of [Pll_intf.S]. *)

(** [family] sets the megafunction's intended_device_family, which is the parameter that
    differs. It comes from [Family.t], so it matches the FAMILY in the .qsf.

    [Attribute] is needed because each output domain comes with a reset synchroniser,
    and that register chain carries [preserve] and [dont_merge]. Core doesn't name a
    device, so the device library passes in its own.

    Each device library applies this once as its [Pll] module. Reach a PLL through
    [Device.Pll]. *)
module Make (_ : sig
    val family : Family.t

    module Attribute : Attribute_intf.S
  end) : Pll_intf.S
