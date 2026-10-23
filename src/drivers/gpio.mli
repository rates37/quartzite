open! Base
open Hardcaml

(** A general-purpose header: pins that each read or drive, chosen per pin and per cycle.

    {2 Electrical limits}

    The headers on the supported boards are 3.3 V LVTTL and are not 5 V tolerant. A 5 V
    signal on a pin can destroy the FPGA. Put a level shifter or a resistor divider
    between a 5 V part and the header. On the DE2-115, jumper JP6 sets the header's I/O
    voltage and the pin table assumes its default (3.3 V).

    {2 Ports}

    Each pin is bidirectional. The design reads every pin through [I.i], and drives pin
    [n] with [O.o] bit [n] when [O.oe] bit [n] is set. A pin with [oe] clear floats and
    only reads. [I.i] returns the level on the pin either way, so a driven pin reads back
    its own value.

    The top level gets these as three ports, [<pad>_i], [<pad>_o] and [<pad>_oe], where
    [pad] is the port name of the board's pins. [tristate_ports] declares them, so
    [Rtl_generator] adds the [Tristate_wrapper] that joins them into one [inout] port
    named [pad].

    {2 Timing}

    A header connects to arbitrary hardware, so no clock relationship exists to
    constrain against. [sdc_constraints] false-paths every pin. A driver for a specific
    part on the header, with a clock and a datasheet, adds its own input and output
    delays. *)

module Make (_ : sig
    (** The header's pins, bit 0 first, all with the same [port]. *)
    val pins : Quartzite.Pin.t list
  end) : sig
  (** The number of pins. *)
  val num_pins : int

  (** The port name of the pins, and of the [inout] port on the wrapper. *)
  val pad : string

  module I : sig
    type 'a t = { i : 'a (** The level on each pin. The top-level port is [<pad>_i]. *) }
    [@@deriving sexp_of]

    include Interface.S with type 'a t := 'a t
  end

  module O : sig
    type 'a t =
      { o : 'a (** The value to drive. The top-level port is [<pad>_o]. *)
      ; oe : 'a
        (** Bit [n] set drives pin [n], and clear leaves it floating. The top-level port
                is [<pad>_oe]. *)
      }
    [@@deriving sexp_of]

    include Interface.S with type 'a t := 'a t
  end

  (** One group (named [pad]) holding [Config.pins]. *)
  val pin_groups : (string * Quartzite.Pin.t list) list

  (** A false path from and to every pin. *)
  val sdc_constraints : Quartzite.Sdc.t list

  (** The one tristate port joining [I.i], [O.o] and [O.oe] into [pad]. *)
  val tristate_ports : Quartzite.Tristate_wrapper.Port.t list

  (** Every pin floating. Start from this and opt in to driving pins with [drive], so a
      pin the design does not mention never drives whatever is connected to it. A
      design's [empty_output] is the same value. *)
  val tristated : Signal.t O.t

  (** A pin of this header. *)
  module Pin : sig
    type t [@@deriving sexp_of, compare, equal]

    (** Raises unless [0 <= index < num_pins]. *)
    val of_index : int -> t

    val to_index : t -> int
  end

  (** The pin's name as the .qsf targets it, e.g., ["gpio\[1\]"]. *)
  val qsf_name : Pin.t -> string

  (** Turns on the FPGA's weak pull-up resistor on [pin], through a WEAK_PULL_UP_RESISTOR
      instance assignment, so the pin reads 1 while nothing drives it. Call it while the
      design elaborates. A simulation ignores it: see [Sim.create ~undriven]. *)
  val weak_pull_up : Pin.t -> unit

  (** The level on [pin]. *)
  val read : Signal.t I.t -> Pin.t -> Signal.t

  (** [o] with [pin] driven to [value], a 1-bit signal. *)
  val drive : Signal.t O.t -> Pin.t -> Signal.t -> Signal.t O.t

  (** [o] with [pin] floating so it only reads. *)
  val set_input : Signal.t O.t -> Pin.t -> Signal.t O.t

  (** The hardware on the other side of the header, for [Board_sim]. *)
  module Sim : sig
    type t

    (** Nothing is connected to any pin. A pin with no driver reads [undriven], which
        defaults to [false]. *)
    val create : ?undriven:bool -> unit -> t

    (** Connects two pins, as a jumper on the header does. *)
    val jumper : t -> Pin.t -> Pin.t -> unit

    (** Drives [pin] from outside the FPGA, or stops driving it with [None]. *)
    val drive : t -> Pin.t -> bool option -> unit

    (** The per-cycle function to pass to [Board_sim.Make(B).attach], given the header's
        ports out of the board's peripheral records:

        {[
          Sim.attach sim (fun o i -> Gpio.Sim.model header o.gpio i.gpio)
        ]}

        It resolves each connected set of pins to one level and sets [i] to it. It reads
        [o] and [oe] as they stood after the last clock edge, so a pin the design drives
        reads back one cycle later. Raises if two drivers on connected pins disagree,
        which on a board is two outputs shorted together. *)
    val model : t -> Bits.t ref O.t -> Bits.t ref I.t -> unit
  end
end
