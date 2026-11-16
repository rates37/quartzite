open! Base
open Hardcaml

(** Quartus synthesis attributes, as [Rtl_attribute.t] values to attach to signals.

    The attributes are the same across the families here, except that ramstyle
    names the family's block RAM. That is why the attributes are reached through
    [Device_intf.S]. [Attribute.Make] is the implementation each device library
    applies.

    An attribute is written into the Verilog on the declaration of its signal, e.g.,
    [(* preserve=1 *)] or [(* ramstyle="M9K" *)]. Quartus ignores an attribute name it
    does not recognise, without an error, so a typo doesn't cause a compile to fail.

    Every attribute here has been through a Quartus 18.1 compile on the DE10-Lite and
    the expected changes in the fit report were observed, except (TODO):
    - [Rom_style] cannot be reached by any design.
    - [Ram_style.mlab] falls back to block RAM, since neither family here has an MLAB.

    [Mult_style.dsp], [Fsm_encoding.one_hot] and [Fsm_encoding.auto] match Quartus'
    defaults, so they act only where the default differs. [dsp] put a 2 by 2 and a 4 by 4
    multiply, which Quartus builds in logic, into an embedded multiplier. [one_hot] and
    [auto] each gave a five-state machine 5 one-hot state bits under the project-wide
    STATE_MACHINE_PROCESSING "MINIMAL BITS", which alone gives it 3. Quartus applies an
    encoding to the register it extracts as the state machine. A register loaded with a
    constant per state can be extracted in place of the state register, and the
    attribute on the state register then has no effect. *)

module type S = sig
  (** Keeps the node and its name through synthesis. Cannot be applied to a port. *)
  val keep : bool -> Rtl_attribute.t

  (** Keeps a register that synthesis would remove or merge, e.g., one driven by a
      constant or duplicated elsewhere. *)
  val preserve : bool -> Rtl_attribute.t

  (** Keeps a node that drives nothing. Synthesis deletes these nodes otherwise. *)
  val noprune : bool -> Rtl_attribute.t

  (** Prevent a register from being merged with an identical one. *)
  val dont_merge : bool -> Rtl_attribute.t

  (** Limits fan-out. The fitter duplicates the driver once the limit is reached. *)
  val maxfan : int -> Rtl_attribute.t

  (** Packs the register into the I/O cell, for tight clock-to-output timing. *)
  val useioff : bool -> Rtl_attribute.t

  (** Uses the register's dedicated enable input in place of a mux in the data path. *)
  val direct_enable : bool -> Rtl_attribute.t

  (** Attaches a .qsf assignment to this node, e.g.,
      ["-name AUTO_SHIFT_REGISTER_RECOGNITION OFF"]. Quartus applies the string as a
      settings-file assignment scoped to the node. Use it for an assignment with no
      attribute of its own. *)
  val altera_attribute : string -> Rtl_attribute.t

  (** Any other attribute, by name and value. E.g. on an M9K family, [Ram_style.block]
      is [custom "ramstyle" "M9K"]. *)
  val custom : string -> string -> Rtl_attribute.t

  (** How an inferred memory is implemented. *)
  module Ram_style : sig
    (** The family's block RAM as given by [Device_intf.S.block_ram]. *)
    val block : Rtl_attribute.t

    (** LUT-based memory. Untested, since neither MAX 10 nor Cyclone IV has an MLAB. *)
    val mlab : Rtl_attribute.t

    (** Registers and logic with no memory block. *)
    val logic : Rtl_attribute.t

    (** Removes the bypass logic synthesis adds for read-during-write behaviour.

        A signal takes one ramstyle. Applying this together with [block] writes two, and
        Quartus keeps the last and reports warning 10890, "overriding existing value for
        attribute ramstyle". Use [block_no_rw_check] for both. *)
    val no_rw_check : Rtl_attribute.t

    (** The family's block RAM without the read-during-write bypass logic, as one value,
        e.g., ["M9K, no_rw_check"]. *)
    val block_no_rw_check : Rtl_attribute.t
  end

  (** How an inferred ROM is implemented.

      Quartus accepts these but no design in this library can reach them. Quartus infers
      a ROM from an array with initial contents and a clocked read. Hardcaml has no
      memory with initial contents: neither [multiport_memory] nor [ram_rbw] takes them,
      and a [mux] over constants does not infer a ROM.

      A contents file does not help either. Quartus 18.1 rejects [ram_init_file] on MAX 10
      with "MIF is not supported for the selected family" and builds the memory from
      logic. [Memory.rom] instantiates the memory primitive, which takes its block type
      from a parameter. *)
  module Rom_style : sig
    val block : Rtl_attribute.t
    val mlab : Rtl_attribute.t
    val logic : Rtl_attribute.t
  end

  (** The state encoding of a state machine. Apply to the state register. *)
  module Fsm_encoding : sig
    val one_hot : Rtl_attribute.t
    val gray : Rtl_attribute.t
    val sequential : Rtl_attribute.t
    val johnson : Rtl_attribute.t

    (** Keeps the encoding as written in the design. *)
    val user : Rtl_attribute.t

    val auto : Rtl_attribute.t
  end

  (** Whether a multiply is built in a DSP block or in logic *)
  module Mult_style : sig
    val dsp : Rtl_attribute.t
    val logic : Rtl_attribute.t
  end

  (** Attaches attributes to a signal and returns the signal so the call can sit inside
      an expression:

      {[
        A.apply A.[ preserve true; dont_merge true ] (reg spec d)
      ]}

      Attributes accumulate. Applying to a signal that already has some keeps both,
      with the most recent first in case of conflicts. They are written on the [wire]
      or [reg] declaration, so name the signal with [--] to find it in the Verilog. *)
  val apply : Rtl_attribute.t list -> Signal.t -> Signal.t
end
