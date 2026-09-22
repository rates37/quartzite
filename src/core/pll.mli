open! Base

module Make (_ : sig
    val family : Family.t

    module Attribute : Attribute_intf.S
  end) : Pll_intf.S
