open! Base
open Hardcaml

(** The interface a design is written against.

    Every width is from the board, since this is a functor over [Board_intf.S]. The same
    design source moves to another board, and a design that does not fit fails to compile
    instead of producing a wrong bitstream.

    {2 Polarity}

    Everything here is positive/active-high logic. [buttons] reads 1 for a pressed
    button, and a set segment bit lights that segment, regardless of what
    [keys_active_low] and [seven_segment_active_low] are. [Rtl_generator] inverts
    at the pins.

    {2 Fields and peripherals}

    The named fields are the four fixed peripherals: switches, buttons, LEDs and displays.
    A board without switches, buttons or LEDs declares that module as [Interface.Empty] and
    the field contributes no port. Anything else a board lacks goes through
    [Peripheral.S]. *)

module Make (B : Board_intf.S) : sig
  module I : sig
    type 'a t =
      { clock : 'a
        (** The board's primary oscillator. [clear] is synchronous to this clock. *)
      ; clear : 'a
      ; other_clocks : 'a B.Clocks.t
        (** The board's remaining oscillators by name, e.g., [i.other_clocks.adc]. A
            design using one clock ignores this field.

            These domains have no reset. [clear] belongs to [clock], so a register on
            another oscillator that reads it crosses a clock domain and needs a
            synchroniser. *)
      ; switches : 'a B.Switches.t (** See [Board_intf.Port]. *)
      ; buttons : 'a B.Keys.t (** 1 means pressed. *)
      ; peripherals : 'a B.Peripherals.I.t
      }
    [@@deriving sexp_of]

    include Interface.S with type 'a t := 'a t
  end

  module O : sig
    type 'a t =
      { leds : 'a B.Leds.t
      ; seven_segment : 'a Seven_segment.t list
      ; peripherals : 'a B.Peripherals.O.t
      }
    [@@deriving sexp_of]

    include Interface.S with type 'a t := 'a t

    (** Replaces [peripherals] with [f] applied to it, so a design reaches one part
        without naming [empty_output.peripherals] such as:

        {[
          { empty_output with leds = i.switches }
          |> O.update_peripherals ~f:(fun p -> { p with vga = vga_out; gpio = gpio_out })
        ]}

        [f] receives the peripherals of the record passed in, so two calls in a pipeline
        keep each other's fields. This stays one level deep only while the board's
        [Peripherals.O] is flat. See [Peripheral]. *)
    val update_peripherals
      :  'a t
      -> f:('a B.Peripherals.O.t -> 'a B.Peripherals.O.t)
      -> 'a t
  end

  (** Every output at zero: displays dark, LEDs off, peripheral outputs low.

      Use it as the base of a record update, so a design names only the outputs it drives:
      [{ empty_output with leds = i.switches }]. *)
  val empty_output : Signal.t O.t

  type create_fn = Scope.t -> Signal.t I.t -> Signal.t O.t

  (** Wraps a design so it becomes its own module in the generated RTL, which keeps the
      hierarchy readable in Quartus and in a waveform viewer. *)
  val hierarchical : ?name:string -> create_fn -> create_fn
end
