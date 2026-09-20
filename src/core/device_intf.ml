(* device_intf.ml *)
open! Base

(** What differs between one FPGA and another. Features a device might not have are
    [option].

    Most of this is family-level: the PLL primitive, the synthesis attributes and the
    block RAM are shared across a family. Flash geometry and the number of ADC blocks
    vary between parts within a family, which is why [part] is here, and why a device
    library is expected to build these with a functor over its per-part data. *)

module type S = sig
  val family : Family.t

  (** The part number at the start of the ordering code, e.g. "10M50" in
      "10M50DAF484C7G". [Board.Make] checks a board's [device] against this so you can't
      pair a board with a device module for a different part. *)
  val part : string

  (** The part's JTAG IDCODE, e.g. [0x031050DD] for the 10M50DA. jtagconfig prints it
      before the device name, and Quartus lists every part's in bin64/pgm_parts.txt.

      This, not jtagconfig's device name, is how a board on the chain is recognised.
      Parts can share an IDCODE, and jtagconfig names a shared one after only some of
      them: the EP4CE115, the EP3C120 and the 10CL120 are all [0x020F70DD], and a
      DE2-115's FPGA reads as "10CL120(Y|Z)/EP3C120/..". *)
  val jtag_idcode : int

  (** The family's dedicated memory block. [Block_ram.bits] gives the capacity, so the
      name and the size can't disagree. *)
  val block_ram : Block_ram.t

  (** How many of those blocks this part has. Unlike the block itself this is per part,
      not per family (e.g., the 10M50 has 182 M9Ks and the 10M08 has 46).

      [Memory.block_ram_bits] multiplies the two, and shows that usage in a fit report. *)
  val block_ram_blocks : int

  (** How much of each resource the part has, in the units a Quartus fitter summary
      counts them in. [block_ram_blocks] is the same idea one resource at a time, and this
      is the rest of the part's overview table.

      A check against it runs before a compile rather than after one, which is what
      [Memory.check_fits] does for block RAM. A field left at zero declares no number.

      [Report.assert_capacity_matches] puts these against the denominators in a fit
      report, which is how a part's numbers get confirmed. *)
  val capacity : Capacity.t

  (** The megafunction an initialised memory is built from, "altsyncram" on every family
      here. Needed because Quartus infers no initialised memory from Verilog on MAX 10: it
      reports "MIF is not supported for the selected family" and builds the memory out of
      logic, so a ROM has to instantiate the primitive. *)
  val memory_primitive : string

  (** .qsf assignments a design needs before this device will initialise a memory from a
      file, as name and value pairs.

      MAX 10 configures itself from flash on the same die, and the image written there
      has no memory contents unless the configuration mode asks for them. A device
      loading from an external serial device needs none, indicated by an empty list. *)
  val memory_initialisation_assignments : (string * string) list

  (** The PLL primitive and how its parameters are encoded differ by family. E.g., altpll
      on MAX 10 and Cyclone IV, altera_pll on Cyclone V. *)
  module Pll : Pll_intf.S

  (** Synthesis attributes. In practice these are the same across Intel families, but
      they go through the device so a future family can differ. *)
  module Attribute : Attribute_intf.S

  (** Which image this device configures itself from at power-up, so a caller can ask for
      a design that survives a power cycle without needing to know the device. MAX 10 has
      flash on the same die and takes a .pof. Cyclone loads from an external serial
      device and takes a .jic, which also has to name that device, e.g. [`Jic "EPCS64"].

      [Toolchain.to_pof] and [Toolchain.to_jic] are what build them. *)
  val configuration_image : [ `Pof | `Jic of string ]

  (** Which I/O bank each physical pin is in, for this exact package. [Io_bank.check]
      folds a board's pin table over it, so a bank holding two supply voltages is an
      error where the board is written rather than an error out of the fitter (which
      would take much longer to surface and waste dev time).

      [None] where a device module has not been given the data, and the check is then
      skipped rather than failing: a new device is not blocked on producing a bank map.
      Generate one from the .pin file of any compile with tools/extract_banks.ml. *)
  val pin_banks : (string * string) list option

  (** {1 Features a device may not have} *)

  val on_die_adc : (module Adc_intf.S) option
  val user_flash : (module Ufm_intf.S) option
end
