open! Base
open Hardcaml

(** Avalon: the bus of Intel IP and Platform Designer systems.

    [Mm] is Avalon-MM, the memory-mapped bus: a master issues reads and writes to word
    addresses, and a slave answers them. [St] is Avalon-ST, the streaming interface.
    [Register_file] is an Avalon-MM slave holding a list of named registers, and
    [Sim_master] drives an Avalon-MM slave from a testbench.

    The widths of a connection differ per instance, so each interface comes from a
    functor over its widths. Signatures are in [Avalon_intf]. *)

module type Mm_spec = Avalon_intf.Mm_spec
module type Mm = Avalon_intf.Mm
module type St_spec = Avalon_intf.St_spec
module type St = Avalon_intf.St

module Mm : sig
  (** Raises if a width is below 1 or [data_bits] is not a multiple of 8. *)
  module Make (Spec : Mm_spec) : Mm with module Spec = Spec
end

module St : sig
  (** Raises if a width is below 1. *)
  module Make (Spec : St_spec) : St with module Spec = Spec
end

(** An Avalon-MM slave exposing named registers, so a host or a Nios II can read status
    and write control. Register [i] in the list is at word address [i].

    The slave supports no bursts and ignores [burstcount]. Platform Designer issues
    only single-word transfers to a slave that declares no [burstcount] port.

    A write sets the bytes of the register that [byteenable] selects and leaves the
    others. Bits above a register's width are dropped. A write to a [`Read_only]
    register or to an address past the last register is accepted and does nothing.

    A read returns the value at the cycle the read is accepted, zero-extended to
    [data_bits]. It returns 0 for a [`Write_only] register and for an address past the
    last register. Reads are pipelined: the slave accepts a command every cycle it does
    not stall and returns read data [read_latency] cycles after acceptance in order.

    Tested on DE10-Lite and DE2-115 connected directly to [Jtag_master.Hardware]. Also
    tested on both boards as a Platform Designer component behind an interconnect, with a
    read latency of 2 and stalls on one cycle in three. The component's _hw.tcl declared
    [addressUnits WORDS], [readLatency] equal to [read_latency], and a [waitrequest]
    port. Nothing here generates that file.

    The board run cannot show the read latency. [readdata] is the addressed register
    delayed by [read_latency], and the JTAG master holds the address steady around each
    read, so a component declaring [readLatency 1] also read correctly. A ModelSim run of
    the same interconnect, with back-to-back reads to different registers, returned all 8
    in order with [readLatency 2] and 4 wrong with [readLatency 1]. *)
module Register_file : sig
  type 'a spec =
    { name : string
    ; width : int
    ; access : [ `Read_only of 'a | `Read_write of 'a -> 'a | `Write_only ]
      (** [`Read_only s]: reads return [s] and writes are ignored.

          [`Read_write f]: a register written by the master and read back unchanged.
          The design receives [f] applied to the stored value.

          [`Write_only]: a register written by the master. The design receives the
          stored value and reads return 0. *)
    }

  (** Returns the word address of the register called [name]. Raises if no register has
      that name. *)
  val address : _ spec list -> string -> int

  module Make (M : Mm) : sig
    (** Builds the slave. The second result has one signal per register, in the order
        of [registers]. For a [`Read_only s] register it is [s]. Registers clear to 0.

        [read_latency] defaults to 1 and must be at least 1. While [stall] is high the
        slave holds [waitrequest] high and accepts nothing. [stall] defaults to low. Set
        it from a design that cannot take a command or from a test to inject stalls.

        Raises if two registers share a name, a width is below 1 or above
        [M.Spec.data_bits], or there are more registers than [M.Spec.address_bits] can
        address. *)
    val create
      :  ?read_latency:int
      -> ?stall:Signal.t
      -> clock:Signal.t
      -> clear:Signal.t
      -> registers:Signal.t spec list
      -> Signal.t M.Master_to_slave.t
      -> Signal.t M.Slave_to_master.t * Signal.t list
  end
end

(** An Avalon-MM master for a Cyclesim testbench, built on
    [Hardcaml_step_testbench.Imperative.Cyclesim]. It lets an expect test drive a slave
    with no real bus.

    The master holds each command while [waitrequest] is high, issues the next command
    as soon as one is accepted, and collects [readdatavalid] responses in parallel. So
    several reads can be outstanding at once. *)
module Sim_master (M : Mm) : sig
  module Step = Hardcaml_step_testbench.Imperative.Cyclesim

  type command =
    | Read of { address : int }
    | Write of
        { address : int
        ; data : int
        ; byteenable : int option (** [None] enables every byte. *)
        }
  [@@deriving sexp_of]

  type t

  (** [master_to_slave] are the simulator's input ports and [slave_to_master] its
      output ports read before the clock edge
      ([Cyclesim.outputs ~clock_edge:Before]), so [waitrequest] is read in the same
      cycle as the command that it stalls.

      [timeout_cycles] (default 1000) bounds how long one [run] waits for a command to
      be accepted or for read data, after which it raises.

      Raises if [M.Spec.data_bits] is above 62, the width OCaml [int]s hold. *)
  val create
    :  ?timeout_cycles:int
    -> master_to_slave:Bits.t ref M.Master_to_slave.t
    -> slave_to_master:Bits.t ref M.Slave_to_master.t
    -> unit
    -> t

  (** Issues [commands] in order and returns the read data (one value per [Read]) in
      order. Returns once every read has its data. *)
  val run : t -> command list -> int list Step.t

  val read : t -> address:int -> int Step.t
  val write : ?byteenable:int -> t -> address:int -> int -> unit Step.t

  (** The number of cycles a command waited on [waitrequest] over the life of [t]. A
      test reads it to confirm that stalls happened. *)
  val stalled_cycles : t -> int
end
