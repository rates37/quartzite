open! Base
open Hardcaml

(** An on-die analogue-to-digital converter. Not all devices have it, so [Device_intf.S]
    it is an option.

    [I] and [O] are concrete records. A caller reaches this signature through a
    first-class module, and with sealed records it could not build an input or read a
    result.

    TODO: only the interface exists. [Max10.Adc.create] raises. *)

module type S = sig
  (** The megafunction instantiated in the generated RTL. *)
  val primitive : string

  (** The number of converter blocks on the die. A board may not wire every block to
      pins. *)
  val num_blocks : int

  (** The number of analogue inputs on one block. How many are reachable depends on the
      board. *)
  val num_channels : int

  (** The width of a conversion result *)
  val resolution_bits : int

  (** Conversions per second for one block shared between its active channels. One
      converter sits behind a multiplexer, so sampling [n] channels gives each about
      [max_sample_rate_hz / n]. *)
  val max_sample_rate_hz : int

  (** The frequency range of the ADC's own clock inclusive. Usually a PLL output. *)
  val clock_range_hz : int * int

  module I : sig
    type 'a t =
      { clock : 'a (** Must be within [clock_range_hz]. *)
      ; clear : 'a
      ; channel : 'a (** The channel to convert. *)
      ; start : 'a (** Pulse high to start a conversion. *)
      }

    include Interface.S with type 'a t := 'a t
  end

  module O : sig
    type 'a t =
      { sample : 'a (** [resolution_bits] wide, valid while [valid] is high. *)
      ; channel : 'a (** The channel [sample] came from. *)
      ; valid : 'a
      }

    include Interface.S with type 'a t := 'a t
  end

  (** Pin assignments for the ADC's dedicated analogue inputs. *)
  val pins : Pin.t list

  (** Raises on every device. The MAX 10's, the only implementation, is not written yet,
      and raises naming the part. *)
  val create : Scope.t -> Signal.t I.t -> Signal.t O.t
end
