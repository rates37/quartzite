open! Base

(** A Verilog module around the generated top level that turns separate input, output, and
    output-enable ports into bidirectional pins.

    Hardcaml's [Signal] and [Circuit] have no [inout] port. A peripheral on bidirectional
    pins, such as a GPIO header or an SDRAM data bus, instead gives the generated top level
    three ports per group of pins: what the pins read, what the design drives, and where it
    drives. This module writes the wrapper that joins them:

    {v
      assign gpio[n] = gpio_oe[n] ? gpio_o[n] : 1'bz;
    v}

    and connects the pins themselves to the input port, so a pin reads its own value while
    the design drives it.

    The wrapper becomes Quartus's top-level entity, so its port names are the ones the
    .qsf assigns pins to. [Rtl_generator] contributes it through [Build_inputs] when a
    board's peripherals declare any [Port.t]. A simulation runs the top level inside the
    wrapper (where the three ports are still separate). *)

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

(** Raises unless [port]'s input is among [inputs] and its output and output enable are
    among [outputs], each [width] bits wide. [verilog] runs it on every port, and
    [Board.Make] runs it against a board's peripherals. *)
val check : inputs:(string * int) list -> outputs:(string * int) list -> Port.t -> unit

(** The wrapper's ports in order: [inputs] and [outputs] with each port's three ports
    replaced by its [pad], at the position of its [input]. The direction is [`Input],
    [`Output] or [`Inout]. *)
val ports
  :  inputs:(string * int) list
  -> outputs:(string * int) list
  -> Port.t list
  -> (string * int * [ `Input | `Output | `Inout ]) list

(** The wrapper module [name], instantiating [core], whose ports are [inputs] and
    [outputs]. Raises if a [Port.t] names a port [core] does not have or one of a
    different width. *)
val verilog
  :  name:string
  -> core:string
  -> inputs:(string * int) list
  -> outputs:(string * int) list
  -> Port.t list
  -> string
