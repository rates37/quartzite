open! Base

(** The implementation of [Attribute_intf.S] shared by every family. *)

(** The attribute names are the same across these families, so the only parameter is the
    block RAM that [Ram_style] and [Rom_style] name.

    Each device library applies this once as its [Attribute] module. A design reaches
    it through [Device_intf.S.Attribute]. Core names no device, so a core helper that
    attaches attributes takes a [(module Attribute_intf.S)] argument. *)
module Make (_ : sig
    val block_ram : Block_ram.t
  end) : Attribute_intf.S
