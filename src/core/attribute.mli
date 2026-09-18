(* attribute.mli *)
open! Base

(** The implementation of [Attribute_intf.S], shared by every Intel family here. *)

(** Attribute spellings are the same across the Intel families targeted here, so the only
    parameter is the family's block RAM, which [Ram_style] and [Rom_style] name.

    A device library applies this once, as its [Attribute] module, and
    [Device_intf.S.Attribute] is how a design reaches it. Core names no device, so a
    helper that attaches attributes takes [(module Attribute_intf.S)] instead. *)
module Make (_ : sig
    val block_ram : Block_ram.t
  end) : Attribute_intf.S
