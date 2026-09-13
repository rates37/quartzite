(* memory.mli *)
open! Base
open Hardcaml

(** Memories that end up in the device's block RAM, and a capacity check that fails in
    the OCaml side instead of in the fitter.

    Not a RAM library. [Hardcaml.Ram] builds the memory and this decides what Quartus does
    with it. Two failures are worth spending a module on:

    - When Quartus declines to infer block RAM it builds the memory out of logic elements
      instead, and the 10M50's 49,760 of them hold about five M9Ks' worth. The report says
      "uninferred RAM logic" among thousands of lines of Info, and the compile fails much
      later somewhere else. Every constructor here carries a [ramstyle] attribute and
      makes the read synchronous, so inference is not left to chance.
    - A memory larger than the part has fails in the fitter after minutes.
      [check_fits] answers the same question from the part's own numbers, and every
      constructor calls it.

    A ROM is a separate case, because Quartus infers no initialised memory from Verilog on
    MAX 10: given an array declaration carrying [ram_init_file] it reports "RAM logic is
    uninferred because MIF is not supported for the selected family" and builds it from
    logic. [rom] instantiates the memory primitive instead. *)

module Make (_ : Device_intf.S) : sig
  (** Every bit of block RAM on the part: the device's [Block_ram.bits] times its
      [block_ram_blocks]. 1,677,312 on the DE10-Lite's 10M50, which is the 1,638 Kbit its
      overview quotes. A fit report's "Total block memory bits" is a percentage of this. *)
  val block_ram_bits : int

  (** How many blocks a memory of this shape costs, taking the cheapest of the block's
      configurations: a memory 8 bits wide and 640 deep is one M9K configured as 1024 words
      of 9 bits, and one 40 bits wide and 1024 deep is five of them side by side in the
      same configuration.

      A lower bound rather than a promise. Measured against the fitter's own M9K count on
      eight shapes for the 10M50, it agreed on seven: 12 by 4096 costs 6 blocks, 1 by
      65536 costs 8, 40 by 1024 costs 5, 8 by 4096 costs 4, 72 by 256 costs 2, and 36 by
      256 and 12 by 512 each cost one. On 9 by 8192 it says 8, one block of nine bits
      stacked eight deep, and the fitter spends 9. *)
  val blocks_used : width:int -> depth:int -> int

  (** Whether a [width] by [depth] memory fits in the part's block RAM. The error names the
      part, both sizes, and what the part has, because the same memory fits one board and
      not another: a 640 by 480 framebuffer at 12 bits per pixel is 3,686,400 bits, which
      is more than twice the 10M50's block RAM and just under the EP4CE115's.

      Capacity is not the only reason a memory fails to reach block RAM, and a passing
      result is not a guarantee. What is checked: that [width] and [depth] are at least
      one, and that the shape fits in the part's blocks under one of the block's
      configurations. What is not: whether the design around the memory lets Quartus infer
      one at all. An asynchronous read, a read and a write of the same address in the same
      cycle, a reset on the output, or more than one write port each stop inference on
      their own. The constructors below avoid the ones they can. *)
  val check_fits : width:int -> depth:int -> unit Or_error.t

  (** {1 Memories}

      Every one of these reads with one cycle of latency, which is what the block RAM
      does: the address is registered inside the block and the data comes out the cycle
      after it is presented.

      [style] defaults to [`Block]. [`Logic] asks for registers and logic instead, which is
      the right answer for a memory of a few words and the wrong one for anything larger.
      [depth] need not be a power of two, but the address must be exactly
      [Signal.address_bits_for depth] wide, and a mismatch raises. *)

  (** One address, shared by the read and the write. Reads the address it is given every
      cycle, and writes it when [write_enable] is high.

      [collision_mode] says what a read sees on a cycle that writes the same address.
      [Read_before_write], the default, is the old contents, and Quartus builds it as
      [READ_DURING_WRITE_MODE_PORT_A = OLD_DATA]. *)
  val single_port
    :  ?style:[ `Block | `Logic ]
    -> ?name:string
    -> ?collision_mode:Ram.Collision_mode.t
    -> clock:Signal.t
    -> address:Signal.t
    -> write_enable:Signal.t
    -> write_data:Signal.t
    -> depth:int
    -> unit
    -> Signal.t

  (** One write port and one read port, each with its own address, and optionally its own
      clock. Quartus builds it as [OPERATION_MODE = DUAL_PORT].

      Reading an address on the same cycle as a write to it is undefined here whatever
      [collision_mode] says, and Quartus warns 276027 about it on every one of these: the
      two ports come out of Hardcaml as separate always blocks, so Quartus treats the read
      port as being on a second clock even when [read_clock] is the same signal. Nothing
      here changes that. A design that has to read what it is writing has to bypass the
      memory itself. *)
  val simple_dual_port
    :  ?style:[ `Block | `Logic ]
    -> ?name:string
    -> ?collision_mode:Ram.Collision_mode.t
    -> ?read_clock:Signal.t (** Defaults to [clock], which is the write clock. *)
    -> ?read_enable:Signal.t (** Defaults to always reading. *)
    -> clock:Signal.t
    -> write_enable:Signal.t
    -> write_address:Signal.t
    -> write_data:Signal.t
    -> read_address:Signal.t
    -> depth:int
    -> unit
    -> Signal.t

  (** There is no true dual-port memory here, the one with two ports that both read and
      write. Hardcaml emits a second write port as a second [always] block over the same
      array, and Quartus does not infer a memory from that shape: it reports "RAM logic is
      uninferred due to unsupported read-during-write behavior" and builds the whole thing
      out of logic elements, which is the failure this module exists to prevent. Reaching
      it needs the primitive instantiated in [BIDIR_DUAL_PORT] mode, as [rom] does for
      ROM mode, and then the memory is a black box to Cyclesim. Nothing in the library
      needs one yet. *)

  (** A ROM, initialised from [contents], one word per element and all of them the same
      width. Reads with one cycle of latency, like the memories above.

      Contributes three things to the project: the [.mif] holding the contents, the
      [MIF_FILE] assignment naming it, and whatever
      [Device_intf.S.memory_initialisation_assignments] the device needs to put memory
      contents into its configuration image at all. On MAX 10 that last one is not optional: without it
      the fitter stops at error 16031 rather than degrading.

      [name] names both the instance and the [.mif], and defaults to "rom". Two ROMs with
      different contents in one design need different names, and two contributions of the
      same name with different contents is an error naming the file.

      Under a flattened scope, which is what [Board_sim] builds, this is a registered
      multiplexer over the contents instead of an instantiated primitive, because a
      megafunction is a black box to Cyclesim. Both paths read the same data with the same
      latency. The multiplexer is the reason a ROM is worth keeping to the size it needs to
      be: a simulation walks all of it. *)
  val rom
    :  ?name:string
    -> Scope.t
    -> contents:Bits.t array
    -> clock:Signal.t
    -> address:Signal.t
    -> Signal.t

  (** The [.mif] text [rom] writes, exposed so a test can read the contents back. Raises if
      [contents] is empty or its elements are not all the same width. *)
  val mif_of_contents : Bits.t array -> string
end
