(* attribute_intf.ml *)
open! Base
open Hardcaml

(** Quartus synthesis attributes, as [Rtl_attribute.t] values so they attach to signals.

    These are the same across Intel families apart from that ramstyle names the
    family's own block RAM, i.e. [Block_ram.to_string] of the device's [block_ram]. That
    one exception is why this goes through [Device_intf.S] instead of being a plain
    top-level module. [Make] is the shared implementation each device library
    applies once.

    An attribute is emitted into the Verilog on the declaration of the signal carrying
    it, as [(* preserve=1 *)] or [(* ramstyle="M9K" *)]. Quartus ignores an
    attribute it does not recognise, so a misspelled name fails silently.

    Every value here has been through a Quartus 18.1 compile for the DE10-Lite and
    changed the fit report as expected. [Rom_style] is the one no design can
    currently reach, for the reason given below. [Mult_style.dsp],
    [Fsm_encoding.one_hot] and [Fsm_encoding.auto] match what Quartus picks unaided on
    the design they were measured with, so they are confirmed as accepted rather than as
    changing anything. [Ram_style.mlab] falls back to the block RAM on both families
    here. *)

module type S = sig
  (** Keep the node and its name through synthesis. Can't be applied to a port. *)
  val keep : bool -> Rtl_attribute.t

  (** Keep a register synthesis would otherwise remove or merge, even if it's driven by a
      constant or duplicated somewhere else. *)
  val preserve : bool -> Rtl_attribute.t

  (** Keep a node that drives nothing, which synthesis would otherwise delete. *)
  val noprune : bool -> Rtl_attribute.t

  (** Stop this register being merged with an identical one. Usually used on a
      synchroniser chain, where merging defeats the whole point of the chain. *)
  val dont_merge : bool -> Rtl_attribute.t

  (** Limit fan-out, so the fitter duplicates the driver instead of routing a signal
      everywhere. *)
  val maxfan : int -> Rtl_attribute.t

  (** Pack the register into the I/O cell. Useful for tight clock-to-output timing. *)
  val useioff : bool -> Rtl_attribute.t

  (** Use the register's dedicated enable rather than a data-path mux. *)
  val direct_enable : bool -> Rtl_attribute.t

  (** Attach a .qsf assignment to this node, e.g.
      ["-name AUTO_SHIFT_REGISTER_RECOGNITION OFF"]. Quartus reads the string as though
      it had been written in the settings file, scoped to the node the attribute sits
      on. This is how to reach an assignment that has no attribute of its own. *)
  val altera_attribute : string -> Rtl_attribute.t

  (** Any other attribute, by name and value. [custom "ramstyle" "M9K"] is what
      [Ram_style.block] returns on a family whose block RAM is the M9K. *)
  val custom : string -> string -> Rtl_attribute.t

  (** How an inferred memory should be implemented. *)
  module Ram_style : sig
    (** The family's block RAM, whichever one [Device_intf.S.block_ram] says. *)
    val block : Rtl_attribute.t

    (** LUT-based distributed RAM. Neither MAX 10 nor Cyclone IV has an MLAB, so
        has not been tested yet. *)
    val mlab : Rtl_attribute.t

    (** Registers and logic, no dedicated memory. *)
    val logic : Rtl_attribute.t

    (** Drop the bypass logic synthesis adds to guarantee read-during-write behaviour,
        leaving the implementation to synthesis. Only correct where a design never reads
        an address on the cycle it writes it.

        A signal only takes one ramstyle and no more. Applying this alongside [block]
        emits two, and Quartus keeps the last and reports warning 10890, "overriding
        existing value for attribute ramstyle". Use [block_no_rw_check] to ask for
        both. *)
    val no_rw_check : Rtl_attribute.t

    (** The family's block RAM without the read-during-write bypass logic, as the one
        value Quartus expects, e.g. ["M9K, no_rw_check"]. *)
    val block_no_rw_check : Rtl_attribute.t
  end

  (** How an inferred ROM should be implemented.

      Quartus honours these, but no design written against this library can reach them,
      (a .mif doesn't change this). A ROM is inferred from an array declaration with
      initial contents and a clocked read, and Hardcaml v0.17 has no initialised memory
      primitive neither [multiport_memory] nor [ram_rbw] takes contents. A [mux] over
      constants does not infer a ROM either.

      Naming the contents in a file is also no route in: Quartus 18.1 rejects
      [ram_init_file] on MAX 10 with "MIF is not supported for the selected family" and
      builds the memory out of logic. [Memory.rom] instantiates the memory primitive
      instead, and an instantiated memory takes its block type from a parameter rather
      than from an attribute. *)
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

  (** Attach attributes to a signal and return it, so a call sits in the middle of an
      expression:

      {[
        A.apply A.[ preserve true; dont_merge true ] (reg spec d)
      ]}

      Attributes accumulate, so applying to a signal that already carries some keeps
      both, most recently applied first. They come out on the [wire] or [reg]
      declaration, so name the signal with [--] to get output that can be read against
      the design. *)
  val apply : Rtl_attribute.t list -> Signal.t -> Signal.t
end

(** The shared implementation, applied once per device library. Attribute spellings are
    the same across the Intel families targeted here, so the only parameter is the name
    of the family's block RAM. *)
module Make (Memory : sig
    val block_ram : Block_ram.t
  end) : S = struct
  let bool name value = Rtl_attribute.create name ~value:(Bool value)
  let string name value = Rtl_attribute.create name ~value:(String value)
  let custom = string
  let keep = bool "keep"
  let preserve = bool "preserve"
  let noprune = bool "noprune"
  let dont_merge = bool "dont_merge"
  let maxfan value = Rtl_attribute.create "maxfan" ~value:(Int value)
  let useioff = bool "useioff"
  let direct_enable = bool "direct_enable"
  let altera_attribute = string "altera_attribute"
  let block_ram = Block_ram.to_string Memory.block_ram

  module Ram_style = struct
    let block = string "ramstyle" block_ram
    let mlab = string "ramstyle" "MLAB"
    let logic = string "ramstyle" "logic"
    let no_rw_check = string "ramstyle" "no_rw_check"
    let block_no_rw_check = string "ramstyle" (block_ram ^ ", no_rw_check")
  end

  module Rom_style = struct
    let block = string "romstyle" block_ram
    let mlab = string "romstyle" "MLAB"
    let logic = string "romstyle" "logic"
  end

  module Fsm_encoding = struct
    let one_hot = string "syn_encoding" "one-hot"
    let gray = string "syn_encoding" "gray"
    let sequential = string "syn_encoding" "sequential"
    let johnson = string "syn_encoding" "johnson"
    let user = string "syn_encoding" "user"
    let auto = string "syn_encoding" "auto"
  end

  module Mult_style = struct
    let dsp = string "multstyle" "dsp"
    let logic = string "multstyle" "logic"
  end

  let apply attributes signal = List.fold attributes ~init:signal ~f:Signal.add_attribute
end
