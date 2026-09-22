open! Base

module Make (_ : sig
    val block_ram : Block_ram.t
  end) : Attribute_intf.S
