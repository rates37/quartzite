open! Base
open Hardcaml

(** Memories that reach the device's block RAM, with the capacity check done in OCaml
    instead of in the fitter.

    [Hardcaml.Ram] builds the memory. This module decides what Quartus does with it, and
    covers two failures:

    - Quartus that declines to infer block RAM builds the memory from logic instead. The
      10M50's 49,760 logic elements hold about five M9Ks' worth, and the report mentions
      "uninferred RAM logic" among thousands of lines of Info before the compile fails
      somewhere else. Every constructor here carries a ramstyle attribute and reads
      synchronously.
    - A memory larger than the part fails a few minutes into the fitter. [check_fits]
      answers the same question from the part's own numbers, and every constructor
      calls it.
    - Memories that each fit but together do not fail the same way. Each constructor
      contributes its block count to [Build_inputs], and [check_design_fits] compares
      the sum with the part. [Rtl_generator] and [Board_sim] call it after elaboration.

    A ROM is a separate case. Quartus infers no initialised memory from Verilog on MAX 10:
    an array with [ram_init_file] reports "RAM logic is uninferred because MIF is not
    supported for the selected family" and comes out as logic. [rom] instantiates the
    memory primitive. *)

module Make (_ : Device_intf.S) : sig
  (** Every block RAM bit on the part: [Block_ram.bits] times [block_ram_blocks]. A fit
      report gives "Total block memory bits" as a percentage of this. *)
  val block_ram_bits : int

  (** The blocks a memory of this shape costs, taking the cheapest of the block's
      configurations.

      This is a lower bound. Against the fitter's own M9K count on eight shapes for the
      10M50 it agreed on seven: 12 by 4096 costs 6 blocks, 1 by 65536 costs 8, 40 by 1024
      costs 5, 8 by 4096 costs 4, 72 by 256 costs 2, and 36 by 256 and 12 by 512 cost one
      each. On 9 by 8192 it says 8, one nine-bit block stacked eight deep, and the fitter
      spends 9. *)
  val blocks_used : width:int -> depth:int -> int

  (** Whether a [width] by [depth] memory fits the part's block RAM. The error names the
      part, both sizes and the part's capacity, since the same memory fits one board and not
      another: a 640 by 480 framebuffer at 12 bits per pixel is 3,686,400 bits, over twice
      the 10M50's block RAM and just under the EP4CE115's.

      Passing does not guarantee the memory reaches block RAM. Checks: that [width] and
      [depth] are at least one, and that the shape fits under one of the block's
      configurations. Not checked: whether the design around the memory allows inference at
      all. An asynchronous read, a read and a write of one address in the same cycle, a
      reset on the output, or a second write port each prevent it. The constructors below
      avoid the ones they can. *)
  val check_fits : width:int -> depth:int -> unit Or_error.t

  (** Whether the memories a design contributed fit the part's block RAM together. The
      error names the part, the total, the capacity and each memory, largest first.

      Counts the [Build_inputs.block_ram_use] contributions only. A [`Logic] memory
      contributes none, and neither does vendor IP that holds block RAM inside its own
      files (e.g., the JTAG UART's FIFOs). [blocks_used] is a lower bound. A design
      within a block or two of the limit can pass this and still fail the fitter. *)
  val check_design_fits : Build_inputs.t -> unit Or_error.t

  (** {1 Memories}

      Each of these reads with one cycle of latency, as the block RAM does. The address is
      registered inside the block and the data appears the cycle after.

      [style] defaults to [`Block]. A [`Block] memory contributes its block count to
      [Build_inputs] under [name] (default ["memory"]). [`Logic] asks for registers and logic,
      which suits a memory of a few words and nothing larger. [depth] need not be a power of
      two, but the address must be exactly [Signal.address_bits_for depth] wide. Mismatch
      raises. *)

  (** One address shared by the read and the write. Reads every cycle, and writes when
      [write_enable] is high.

      read returns [collision_mode] on a cycle that writes the same address. The
      default [Read_before_write] returns the old contents, which Quartus builds as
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

  (** One write port and one read port, each with its own address and optionally its own
      clock. Quartus builds it as [OPERATION_MODE = DUAL_PORT].

      Reading an address on the cycle it is written is undefined here whatever
      [collision_mode] says, and Quartus warns 276027 about it on every one of these.
      Hardcaml emits the two ports as separate always blocks, so Quartus treats the read
      port as being on a second clock even when [read_clock] is the same signal. *)
  val simple_dual_port
    :  ?style:[ `Block | `Logic ]
    -> ?name:string
    -> ?collision_mode:Ram.Collision_mode.t
    -> ?read_clock:Signal.t (** Defaults to [clock] (the write clock). *)
    -> ?read_enable:Signal.t (** Defaults to reading every cycle. *)
    -> clock:Signal.t
    -> write_enable:Signal.t
    -> write_address:Signal.t
    -> write_data:Signal.t
    -> read_address:Signal.t
    -> depth:int
    -> unit
    -> Signal.t

  (** There is no actual dual-port memory here with two ports that each read and write.
      Hardcaml emits a second write port as a second always block over one array, and
      Quartus doesn't infer memory primitives from that. It reports "RAM logic is
      uninferred due to unsupported read-during-write behavior" and builds the whole
      thing from logic. Reaching a true dual-port memory needs the primitive
      instantiated in BIDIR_DUAL_PORT mode, as [rom] does for ROM mode, and the memory
      is then a black box to Cyclesim. *)

  (** A ROM storing [contents] one word per element, every word has the same width.
      Reads with one cycle of latency.

      Contributes its block count (see [check_design_fits]), and three things to the
      project: the .mif with the contents, the MIF_FILE assignment naming it, and the device's
      [Device_intf.S.memory_initialisation_assignments] (required on MAX 10, without it
      the fitter stops at error 16031).

      [name] names the instance and the .mif, and defaults to "rom". Two ROMs with different
      contents need different names, since the same name with different contents is an error
      naming the file.

      In a flattened scope, which is what [Board_sim] builds, this is a registered
      multiplexer over the contents instead of an instance for Cyclesim compatibility.
      Both read the same data with the same latency. *)
  val rom
    :  ?name:string
    -> Scope.t
    -> contents:Bits.t array
    -> clock:Signal.t
    -> address:Signal.t
    -> Signal.t

  (** The .mif text [rom] writes, with hexadecimal addresses and binary data. Exposed so a
      test can read the contents. Raises if [contents] is empty or its words are not all
      the same width. *)
  val mif_of_contents : Bits.t array -> string
end
