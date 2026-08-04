(* attribute_intf.ml *)
open! Base
open Hardcaml

(** Quartus synthesis attributes, as [Rtl_attribute.t] values so they attach to signals
    the same way Hardcaml's built-in Vivado attributes do.

    These are the same across Intel families apart from that ramstyle names the
    family's own block RAM, i.e. [Block_ram.to_string] of the device's [block_ram]. That
    one exception is why this goes through [Device_intf.S] instead of being a plain
    top-level module.

    TODO: these are built but not yet used or tested. [Max10.Attribute] implements the
    whole signature, and the values it returns are ordinary [Rtl_attribute.t], so
    attaching one with [Signal.add_attribute] ought to work. Nothing in the library does
    that yet, and no test checks that an attribute reaches the generated Verilog, so treat
    it as unverified until something does. *)

module type S = sig
  (** Keep the node and its name through synthesis. Can't be applied to a port. *)
  val keep : bool -> Rtl_attribute.t

  (** Keep a register synthesis would otherwise remove or merge, even if it's driven by a
      constant or duplicated somewhere else. *)
  val preserve : bool -> Rtl_attribute.t

  (** Keep a node that drives nothing, which synthesis would otherwise delete. *)
  val noprune : bool -> Rtl_attribute.t

  (** Stop this register being merged with an identical one. Usually you want this on a
      synchroniser chain, where merging defeats the whole point of the chain. *)
  val dont_merge : bool -> Rtl_attribute.t

  (** Limit fan-out, so the fitter duplicates the driver instead of routing one signal
      everywhere. *)
  val maxfan : int -> Rtl_attribute.t

  (** Pack the register into the I/O cell. Useful for tight clock-to-output timing. *)
  val useioff : bool -> Rtl_attribute.t

  (** Use the register's dedicated enable rather than a data-path mux. *)
  val direct_enable : bool -> Rtl_attribute.t

  (** Escape hatch for any altera_attribute we haven't given a name to. The string goes
      into the generated RTL unchanged. *)
  val altera_attribute : string -> Rtl_attribute.t

  (** How an inferred memory should be implemented. *)
  module Ram_style : sig
    (** The family's block RAM, whichever one [Device_intf.S.block_ram] says. *)
    val block : Rtl_attribute.t

    (** LUT-based distributed RAM. *)
    val mlab : Rtl_attribute.t

    (** Registers and logic, no dedicated memory. *)
    val logic : Rtl_attribute.t
  end

  module Rom_style : sig
    val block : Rtl_attribute.t
    val mlab : Rtl_attribute.t
    val logic : Rtl_attribute.t
  end

  (** State encoding. Apply to the state register. *)
  module Fsm_encoding : sig
    val one_hot : Rtl_attribute.t
    val gray : Rtl_attribute.t
    val sequential : Rtl_attribute.t
    val johnson : Rtl_attribute.t

    (** Use the encoding exactly as written instead of letting synthesis pick. *)
    val user : Rtl_attribute.t

    val auto : Rtl_attribute.t
  end

  (** Whether a multiply ends up in a DSP block or in ordinary logic. *)
  module Mult_style : sig
    val dsp : Rtl_attribute.t
    val logic : Rtl_attribute.t
  end
end
