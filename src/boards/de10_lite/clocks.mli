open! Base
open Hardcaml
open Quartzite

(** The DE10-Lite's oscillators.

    A design reads the secondary clocks through [User_application.I.other_clocks], e.g.,
    [i.other_clocks.adc] for the 10 MHz clock the on-die ADC requires. These domains have
    no reset, and [clear] belongs to the primary clock. A signal crossing between domains
    must have a synchroniser. *)

module Oscillator : sig
  (** 50 MHz,: the board's [primary_clock]. *)
  val clk1 : Clock.t

  (** A second 50 MHz oscillator, independent of [clk1]. *)
  val clk2 : Clock.t

  (** 10 MHz, for the on-die ADC. *)
  val adc : Clock.t

  (** All three in the order the board declares them. *)
  val all : Clock.t list
end

type 'a t =
  { clk2 : 'a
  ; adc : 'a
  }
[@@deriving sexp_of]

include Interface.S with type 'a t := 'a t

(** The oscillator behind each field *)
val clocks : Clock.t t
