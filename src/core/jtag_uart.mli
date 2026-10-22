open! Core
open Hardcaml

(** A console over the JTAG cable: the design sends and receives bytes and the host end
    is [nios2-terminal]. No Nios II CPU is involved.

    {[
      (* echo every byte back *)
      let tx = { With_valid.valid = wire 1; value = wire 8 } in
      let uart = Jtag_uart.create scope domain ~tx in
      tx.valid <== uart.rx.valid;
      tx.value <== uart.rx.value
    ]}

    {v
      $ quartzite terminal
    v}

    The FPGA side is Intel's [altera_avalon_jtag_uart], an Avalon-MM slave with a 64-byte
    FIFO in each direction. [create] puts it in a Platform Designer system, which Quartus
    generates during analysis and synthesis and drives it from a small state machine. The
    machine polls the slave for received bytes and writes bytes to send.

    {2 When nobody is listening}

    With no terminal attached, nothing drains the send FIFO, and it fills after 64 bytes.
    A byte that finds the FIFO full waits up to [drop_after] (default
    [default_drop_after]) for space, holding [tx_ready] low. After that the byte is
    dropped, and later bytes are dropped at once for as long as the FIFO stays full, with
    [tx_ready] high. A design never stalls for longer than [drop_after] because no host is
    attached. When a terminal attaches and drains the FIFO, sending resumes.

    The wait also covers a burst longer than the FIFO while a terminal is attached, as
    long as the terminal drains 64 bytes within [drop_after]. Raise [drop_after] if a long
    burst loses bytes.

    {2 Throughput}

    The state machine takes 4 to 6 clock cycles per byte. The JTAG link is far slower than
    that so the link is the bottleneck and sets the rate.

    Run on the DE10-Lite and the DE2-115, typing into nios2-terminal and through
    system-console's bytestream service. nios2-terminal sends Enter as a carriage return
    alone, so a design that echoes should follow it with a line feed. The examples in
    the examples/ directory do. *)

(** 64: the depth of each FIFO in the generated IP. *)
val fifo_depth : int

(** 200 ms. *)
val default_drop_after : Time_ns.Span.t

module O : sig
  type 'a t =
    { rx : 'a With_valid.t (** A byte from the host - valid for one cycle. *)
    ; tx_ready : 'a (** High when [create] takes a byte from [tx] on this cycle. *)
    }
end

(** The slave's own signals as per what the generated IP names them. [read_n] and [write_n]
    are active low. [address] 0 is the data register and 1 the control register. *)
module Slave : sig
  module I : sig
    type 'a t =
      { chipselect : 'a
      ; address : 'a
      ; read_n : 'a
      ; write_n : 'a
      ; writedata : 'a
      }
    [@@deriving hardcaml]
  end

  module O : sig
    type 'a t =
      { readdata : 'a
      ; waitrequest : 'a
      }
    [@@deriving hardcaml]
  end
end

(** The Platform Designer system [create] adds to the project as the text of a .qsys
    file. *)
val qsys : family:Family.t -> device:string -> clock_hz:int -> string

(** The entity [create] instantiates, and the base name of the .qsys file. *)
val entity : string

(** Instantiates the JTAG UART in [domain] and the state machine that drives it. A byte
    is sent on each cycle where [tx.valid] and [tx_ready] are both high.

    [family] and [device] are the board's. [Design.Make] provides [Jtag_uart.create]
    with them filled in.

    In a flattened scope (which [Board_sim] builds), the IP is replaced by [Model] with no
    host attached: nothing is received, and sent bytes fill the FIFO and are then dropped
    as described above. *)
val create
  :  ?instance:string
  -> ?drop_after:Time_ns.Span.t
  -> Scope.t
  -> family:Family.t
  -> device:string
  -> Domain.t
  -> tx:Signal.t With_valid.t
  -> Signal.t O.t

(** Sends [string] once each time [trigger] is high while idle. [ready] is [tx_ready]
    from [create]. A trigger while a string is being sent is ignored. Raises on an empty
    string. *)
val puts
  :  Domain.t
  -> trigger:Signal.t
  -> ready:Signal.t
  -> string
  -> Signal.t With_valid.t

(** Allows the warnings the generated IP causes in every compile: 12241 for its JTAG
    ports, 12251 for its unconnected interrupt, and 332049 and 332174 for false paths
    Quartus' default timing script sets on registers it does not have. Combine it into
    the design's policy. *)
val message_policy : Message_policy.t

(** {1 The host side} *)

module Host : sig
  (** Runs nios2-terminal with this process's stdin and stdout, and returns when it
      exits.

      On a terminal, this process reads the keys itself in raw mode and passes them to
      nios2-terminal. Ctrl-C, Ctrl-D or the terminal closing stops it. If nios2-terminal
      exits first, this returns its exit status with the terminal restored. [quit_after]
      quits after that many seconds for a script. [cable] picks the cable, as
      nios2-terminal's --cable does, e.g., ["USB-Blaster [USB-0]"]. Errors if
      nios2-terminal exits non-zero, e.g., if it doesn't find JTAG UART. *)
  val terminal
    :  ?cable:string
    -> ?quit_after:int
    -> Toolchain.t
    -> unit
    -> unit Or_error.t

  (** The arguments [terminal] passes to nios2-terminal. Exposed so it can be tested. *)
  val arguments : ?cable:string -> ?quit_after:int -> unit -> string list
end

(** {1 Exposed for tests} *)

(** The state machine alone, driving [slave_o] and returning the slave's inputs. *)
val driver
  :  drop_after_cycles:int
  -> Domain.t
  -> tx:Signal.t With_valid.t
  -> slave_o:Signal.t Slave.O.t
  -> Signal.t O.t * Signal.t Slave.I.t

(** A model of the slave in Hardcaml, written from the generated RTL: each command holds
    [waitrequest] high for its first cycle and completes on the second, read data is
    valid on the second, and a write to a full FIFO is dropped. [host_tx] is a byte the
    host types. [host_rx_ready] takes the byte [host_rx] offers. *)
module Model : sig
  type t =
    { slave : Signal.t Slave.O.t
    ; host_rx : Signal.t With_valid.t
    }

  val create
    :  Domain.t
    -> Signal.t Slave.I.t
    -> host_tx:Signal.t With_valid.t
    -> host_rx_ready:Signal.t
    -> t
end
