open! Base

(** A Verilog module around the generated top level that turns separate input, output, and
    output-enable ports into bidirectional pins, and leaves off the pins a design does not
    use.

    {2 Bidirectional pins}

    Hardcaml's [Signal] and [Circuit] have no [inout] port. A peripheral on bidirectional
    pins, such as a GPIO header or an SDRAM data bus, instead gives the generated top level
    three ports per group of pins: what the pins read, what the design drives, and where it
    drives. This module writes the wrapper that joins them:

    {v
      assign gpio[n] = gpio_oe[n] ? gpio_o[n] : 1'bz;
    v}

    and connects the pins themselves to the input port, so a pin reads its own value while
    the design drives it.

    {2 Unused pins}

    An input bit no output depends on gets no port on the wrapper, and the top level reads
    a constant 0 there instead. A bidirectional pin whose output enable is a constant 0
    becomes an input, or gets no port if nothing reads it. One whose output enable is a
    constant 1 becomes an output if nothing reads it. Outputs always keep their pins, so a
    blank display or an LED held off is driven to a known level (not left floating).

    A port with every bit kept is declared as a bus, e.g., [input \[9:0\] sw]. A port with
    some bits left off gets one scalar port per kept bit, named after its pin with a
    Verilog escaped identifier, e.g., [input \\sw\[0\] ]. Quartus names that port
    [sw\[0\]], so the .qsf and the .sdc address it as they would one bit of the bus.

    {2 Instances beside the core}

    A [Wrapper_instance.t] is a module such as a vendor IP that the wrapper instantiates
    beside the core. Each pin group it takes is declared whole, as an [output] or an
    [inout], and connected to the instance. The core's own port for those pins is left
    unconnected, and its input from them reads 0. The ports a design added to the core
    with [Core_port] become wires between the core and the instance.

    The wrapper becomes Quartus's top-level entity, so its port names are the ones the
    .qsf assigns pins to. [Rtl_generator] contributes it through [Build_inputs]. A
    simulation runs the top level inside the wrapper (where every port is still there). *)

module Port : sig
  (** One group of bidirectional pins. [pad] names the [inout] port on the wrapper and
      must match the [port] of the group's pins. The other three name ports of the
      generated top level. All [width] bits wide. *)
  type t =
    { pad : string
    ; width : int
    ; input : string (** What the pins read. *)
    ; output : string (** The value the design drives. *)
    ; output_enable : string (** Bit [n] set drives pin [n]. Clear leaves it floating. *)
    }
  [@@deriving sexp_of, equal]
end

(** An error unless [port]'s input is among [inputs] and its output and output enable are
    among [outputs], each [width] bits wide. [Board.Make] runs it against a board's
    peripherals. *)
val check_or_error
  :  inputs:(string * int) list
  -> outputs:(string * int) list
  -> Port.t
  -> unit Or_error.t

(** [check_or_error], raising its error. [create] runs it on every port. *)
val check : inputs:(string * int) list -> outputs:(string * int) list -> Port.t -> unit

(** The direction of one pin on the wrapper. *)
type direction =
  | Input
  | Output
  | Inout
[@@deriving sexp_of, equal]

type t

(** The wrapper module [name] around [core], whose ports are [inputs] and [outputs].

    [read port bit] says whether the top level reads that bit of input [port].
    [output_enable port bit] gives that bit of an output-enable port where it is a
    constant. Pass [read] as always true and [output_enable] as always [None] to keep
    every pin. [pins] names each pin, so a bit kept on its own is named after its pin. A
    bit with no pin in [pins] is named [port\[bit\]].

    [instances] are modules to instantiate beside [core]. [core_ports] are the ports the
    design added to [core], with their widths, for the instances to connect to.

    Raises if a [Port.t] names a port [core] does not have, one of a different width, if
    an instance takes a pin group that is not an output or bidirectional group of [core],
    if two take one group, or if an instance names a core port not in [core_ports]. *)
val create
  :  ?instances:Wrapper_instance.t list
  -> ?core_ports:(string * int) list
  -> name:string
  -> core:string
  -> inputs:(string * int) list
  -> outputs:(string * int) list
  -> tristates:Port.t list
  -> pins:Pin.t list
  -> read:(string -> int -> bool)
  -> output_enable:(string -> int -> bool option)
  -> unit
  -> t

(** Each pin the wrapper has, as the .qsf names it (e.g., [sw\[0\]] or [clock_50]), with
    its direction, in port order. *)
val pins : t -> (string * direction) list

(** Each pin of the core's ports that the wrapper leaves off, as the .qsf names it. *)
val pins_left_off : t -> string list

(** The wrapper's ports as declared, with their widths: a bus once at its width, and a bit
    kept on its own once at width 1. *)
val ports : t -> (string * int) list

val verilog : t -> string
