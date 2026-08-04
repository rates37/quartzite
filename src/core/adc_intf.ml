(* adc_intf.ml *)
open! Base
open Hardcaml

(** An on-die analogue-to-digital converter. MAX 10 has one, Cyclone IV E doesn't, so
    [Device_intf.S] holds this as an option.

    TODO: interface only so far. [Max10.Adc.create] raises, so nothing can use this yet.

    [I] and [O] are written out as concrete records instead of opaque [Interface.S]
    modules. You reach this through a first-class module ([(module Adc_intf.S) option]),
    if the record fields were sealed the caller couldn't build an input or read a
    result out. *)

module type S = sig
  (** The megafunction to instantiate in the generated RTL. *)
  val primitive : string

  (** How many converter blocks are on the die. A board doesn't have to wire all of them
      out to pins. *)
  val num_blocks : int

  (** How many analogue inputs one block has. How many you can actually reach is a
      property of the board, not the device. *)
  val num_channels : int

  (** Width of a conversion result. *)
  val resolution_bits : int

  (** Conversions per second across a block, {i shared} between whichever channels are
      active rather than available to each one. There's a single converter behind a
      multiplexer, so sampling [n] channels gives you about [max_sample_rate_hz / n] each.
      This is an easy one to misread. *)
  val max_sample_rate_hz : int

  (** The ADC needs its own clock. Bounds are inclusive; a PLL output is the usual
      source. *)
  val clock_range_hz : int * int

  module I : sig
    type 'a t =
      { clock : 'a (** ADC clock, which has to be inside [clock_range_hz]. *)
      ; clear : 'a
      ; channel : 'a (** Which channel to convert. *)
      ; start : 'a (** Pulse high to start a conversion. *)
      }

    include Interface.S with type 'a t := 'a t
  end

  module O : sig
    type 'a t =
      { sample : 'a (** [resolution_bits] wide, meaningful when [valid] is high. *)
      ; channel : 'a (** Which channel [sample] came from. *)
      ; valid : 'a
      }

    include Interface.S with type 'a t := 'a t
  end

  (** Pin assignments for the ADC's dedicated analogue inputs if it needs any. *)
  val pins : Pin.t list

  val create : Scope.t -> Signal.t I.t -> Signal.t O.t
end
