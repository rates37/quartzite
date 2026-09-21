(* user_application.mli *)
open! Base
open Hardcaml

(** The interface you write a design against.

    It's a functor over [Board_intf.S], so every width comes from the board instead of
    being written into the design. The same source moves between boards, and if it doesn't
    fit you get a compile error rather than a bitstream that's wrong.

    {2 Polarity}

    Everything here is positive logic. Boards disagree about polarity (see
    [keys_active_low] and [seven_segment_active_low]) and none of that shows up in a
    design: [buttons] reads 1 when a button is pressed, and resetting a segment bit lights
    that segment. [Rtl_generator] does the inverting at the pins.

    {2 Which things are plain fields and which are peripherals}

    Plain fields are for the four fixed peripherals: switches, buttons, LEDs and displays.
    A board without switches, buttons or LEDs declares that module as
    [Interface.Empty], and the field has no port. Anything else a board might not have
    goes through [Peripheral.S]. *)

module Make (B : Board_intf.S) : sig
  module I : sig
    type 'a t =
      { clock : 'a
        (** The board's primary oscillator. [clear] should be synchronous to this one. *)
      ; clear : 'a
      ; other_clocks : 'a B.Clocks.t
        (** The board's remaining oscillators, by name: [i.other_clocks.adc] on a board
            that has an ADC clock. A design needing only one clock ignores this field.

            Nothing resets these domains. [clear] belongs to [clock], so a register
            clocked by another oscillator that reads it is crossing a clock domain.
            Synchronise first. *)
      ; switches : 'a B.Switches.t
        (** A signal on a board that has switches. See [Board_intf.Port]. *)
      ; buttons : 'a B.Keys.t (** 1 means pressed, whatever the board's wiring does. *)
      ; peripherals : 'a B.Peripherals.I.t
      }
    [@@deriving sexp_of]

    include Interface.S with type 'a t := 'a t
  end

  module O : sig
    type 'a t =
      { leds : 'a B.Leds.t (** The board's LED bank (LEDR on the DE boards). *)
      ; seven_segment : 'a Seven_segment.t list
      ; peripherals : 'a B.Peripherals.O.t
      }
    [@@deriving sexp_of]

    include Interface.S with type 'a t := 'a t
  end

  (** Every output tied to zero: displays dark, LEDs off, peripherals driven low.

      Use it as the base of a record update so a design only names what it actually
      drives: [{ empty_output with leds = i.switches }] rather than listing every
      peripheral it doesn't touch. *)
  val empty_output : Signal.t O.t

  type create_fn = Scope.t -> Signal.t I.t -> Signal.t O.t

  (** Wraps a design so it comes out as its own module in the generated RTL. Makes the
      hierarchy readable in Quartus and in a waveform viewer. *)
  val hierarchical : ?name:string -> create_fn -> create_fn
end
