open! Base

(** The properties that differ between FPGA devices. A feature a device may lack is an
    [option].

    Most of this is set per family: the PLL primitive, the synthesis attributes and the
    block RAM type. Flash size and ADC count vary between parts of one family, so a device
    library builds this signature with a functor over its per-part data. *)

module type S = sig
  val family : Family.t

  (** The part number at the start of the ordering code, e.g., ["10M50"] in
      ["10M50DAF484C7G"]. [Board.check_device] compares a board's [device] against
      this. *)
  val part : string

  (** The part's JTAG IDCODE, e.g., [0x031050DD] for the 10M50DA. jtagconfig prints it
      before the device name, and Quartus lists every part's IDCODE in the file
      bin64/pgm_parts.txt.

      quartzite finds a board on the JTAG chain by this number instead of the device name.
      Several parts can share an IDCODE, and jtagconfig names only some of them. The
      EP4CE115, EP3C120 and 10CL120 are all [0x020F70DD], so a DE2-115 reads as
      "10CL120(Y|Z)/EP3C120/..". *)
  val jtag_idcode : int

  (** The family's memory block. [Block_ram.bits] gives its capacity. *)
  val block_ram : Block_ram.t

  (** The number of memory blocks on this part. This can vary within a family, e.g., the
      10M50 has 182 M9Ks and the 10M08 has 46. [Memory.block_ram_bits] multiplies it by
      the block size. *)
  val block_ram_blocks : int

  (** The part's resources in the units of what the Quartus fitter summary uses. A field
      left at zero means the number is unknown.

      These numbers allow for a check before a compile, as [Memory.check_fits] does for
      block RAM. [Report.assert_capacity_matches] compares them against the totals in a fit
      report to confirm them. *)
  val capacity : Capacity.t

  (** The megafunction for an initialised memory, ["altsyncram"] on every family here.
      Note: Quartus does not infer an initialised memory from Verilog on MAX 10. It
      reports "MIF is not supported for the selected family" and builds the memory from
      logic, so a ROM has to instantiate this primitive directly. *)
  val memory_primitive : string

  (** The .qsf assignments, as name and value pairs, that this device needs before it
      initialises a memory from a file.

      MAX 10 configures from flash on the same die. The image written there contains no
      memory contents unless the configuration mode includes them. *)
  val memory_initialisation_assignments : (string * string) list

  (** The PLL primitive and its parameter encoding, e.g., altpll on MAX 10 and Cyclone
      IV. *)
  module Pll : Pll_intf.S

  (** Synthesis attributes. These are the same across the families tested so far, but
      each device provides its own in case a family might differ. *)
  module Attribute : Attribute_intf.S

  (** The image the device loads at power-up, so a caller can build a design that
      survives a power cycle without knowing the device. MAX 10 has flash on the die and
      takes a .pof. Cyclone IV loads from an external serial flash and takes a .jic,
      which names that flash, e.g., [`Jic "EPCS64"]. [Toolchain.to_pof] and
      [Toolchain.to_jic] build each image. *)
  val configuration_image : [ `Pof | `Jic of string ]

  (** The I/O bank of each pin in this exact package. [Io_bank.check] uses it to report
      a bank with two supply voltages when the board is linked. Otherwise the error only
      appears when the fitter runs, several minutes into a compile.

      [None] for a device without a bank map, and the check is skipped. Generate a map
      from the .pin file of any compile with tools/extract_banks.ml. *)
  val pin_banks : (string * string) list option

  (** {1 Optional features} *)

  val on_die_adc : (module Adc_intf.S) option
  val user_flash : (module Ufm_intf.S) option
end
