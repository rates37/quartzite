(* device_intf.ml *)
open! Base

(** What differs between one FPGA and another. Features a device might not have are
    [option], so a board gets a compile-time answer to "does my device have an ADC?".

    Most of this is family-level: the PLL primitive, the synthesis attributes and the
    block RAM are shared across a family. Some of it isn't. Flash geometry and the number
    of ADC blocks vary between parts within a family, which is why [part] is here, and why
    a device library is expected to build these with a functor over its per-part data. *)

module type S = sig
  val family : Family.t

  (** The part number at the start of the ordering code, e.g. "10M50" in
      "10M50DAF484C7G". [Board.Make] checks a board's [device] against this so you can't
      pair a board with a device module for a different part. *)
  val part : string

  (** The family's dedicated memory block. [Block_ram.bits] gives the capacity, so the
      name and the size can't disagree. *)
  val block_ram : Block_ram.t

  (** The PLL primitive and how its parameters are encoded differ by family: altpll on
      MAX 10 and Cyclone IV, altera_pll on Cyclone V. *)
  module Pll : Pll_intf.S

  (** Synthesis attributes. In practice these are the same across Intel families, but
      they go through the device so a future family can differ. *)
  module Attribute : Attribute_intf.S

  (** {1 Features a device may not have} *)

  val on_die_adc : (module Adc_intf.S) option
  val user_flash : (module Ufm_intf.S) option
end
