open! Base
open Hardcaml

(** An on-die analogue-to-digital converter. [Device_intf.S] has it as an option.

    [I] and [O] are concrete records. A caller reaches this signature through a
    first-class module, and with sealed records it could not build an input or read a
    result. *)

module Channel = struct
  (** What one conversion measures. *)
  type t =
    | Input of int
    (** An analogue input of the block, numbered as the device's pins are, e.g.,
        [Input 1] for ADC1IN1 on a MAX 10. Which inputs reach a connector depends on the
        board. *)
    | Temperature_sensor (** The die's temperature sensing diode. *)
  [@@deriving sexp_of, compare, equal]
end

(** A list of codes per channel for the simulation model to return, in order then
    from the start again. A channel the list does not name reads as 0. *)
module Stimulus = struct
  type t = (Channel.t * int list) list [@@deriving sexp_of]
end

module type S = sig
  (** The megafunction instantiated in the generated RTL. *)
  val primitive : string

  (** The number of converter blocks on the die. [create] drives the first. *)
  val num_blocks : int

  (** The analogue inputs of one block, as [Channel.Input] takes them. *)
  val inputs : int list

  (** The width of a conversion result. *)
  val resolution_bits : int

  (** Conversions per second for one block, shared between the channels it converts.
      One converter is behind a multiplexer, so sampling [n] channels gives each about
      [max_sample_rate_hz / n]. *)
  val max_sample_rate_hz : int

  (** The voltage of the full-scale code, in millivolts. *)
  val reference_millivolts : int

  (** The width of a channel number in [I] and [O]. *)
  val channel_bits : int

  (** The channel number [I.channel] takes for [channel]. *)
  val channel_number : Channel.t -> int

  module I : sig
    type 'a t =
      { channel : 'a (** [channel_bits] wide, from [channel_number]. *)
      ; start : 'a
        (** High for one cycle while [ready] is high starts a conversion of
            [channel]. A [start] while [ready] is low is ignored. *)
      }

    include Interface.S with type 'a t := 'a t
  end

  module O : sig
    type 'a t =
      { ready : 'a (** No conversion is waiting to start, so a [start] now is taken. *)
      ; sample : 'a (** [resolution_bits] wide, valid while [valid] is high. *)
      ; channel : 'a (** The channel [sample] came from. *)
      ; valid : 'a (** High for one cycle per conversion. *)
      }

    include Interface.S with type 'a t := 'a t
  end

  (** Instantiates the converter. [domain] is the clock [I] and [O] are on. [adc_clock]
      is the clock a PLL turns into the converter's own clock. A board with an ADC
      usually has an oscillator for it. Raises if the PLL cannot make that clock from
      [adc_clock]'s frequency exactly. [device] is the FPGA's ordering code, e.g.,
      10M50DAF484C7G.

      In a flattened scope the converter is a model that takes as many cycles of
      [domain] per conversion as [max_sample_rate_hz] allows, and returns the codes
      [stimulus] gives. *)
  val create
    :  ?instance:string
    -> ?stimulus:Stimulus.t
    -> Scope.t
    -> device:string
    -> domain:Domain.t
    -> adc_clock:Domain.t
    -> Signal.t I.t
    -> Signal.t O.t

  (** [create], converting each of [channels] in turn, forever. Returns the latest sample
      of each channel in the order given, with [valid] high from that channel's first
      conversion on. Raises on an empty list. *)
  val scan
    :  ?instance:string
    -> ?stimulus:Stimulus.t
    -> Scope.t
    -> device:string
    -> domain:Domain.t
    -> adc_clock:Domain.t
    -> channels:Channel.t list
    -> Signal.t With_valid.t list

  (** The voltage at the input a sample came from, in millivolts. Unsigned, as wide as
      [reference_millivolts] needs. *)
  val to_millivolts : Signal.t -> Signal.t

  (** The die temperature a [Temperature_sensor] sample gives, in whole degrees Celsius,
      as an 8-bit signed value. *)
  val to_celsius : Signal.t -> Signal.t

  (** [to_celsius], for a test or a host. *)
  val celsius_of_code : int -> int

  (** The warnings a design using [create] adds to a compile. Combine it into the
      design's policy. *)
  val message_policy : Message_policy.t
end
