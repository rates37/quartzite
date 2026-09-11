(* clocks.mli *)
open! Base
open Hardcaml
open Quartzite

(** The DE10-Lite's oscillators.

    A design reads these through [User_application.I.other_clocks]:
    [i.other_clocks.adc] is the 10 MHz clock the on-die ADC requires. Nothing resets these
    domains, and [clear] belongs to the primary clock, so anything crossing between them
    needs a synchroniser.

    Written transparently because sealing the record would leave the fields unreachable,
    which is the whole point of naming them. *)

module Oscillator : sig
  (** The 50 MHz oscillator and the board's [primary_clock]. *)
  val clk1 : Clock.t

  (** A second 50 MHz oscillator independent of [clk1]. *)
  val clk2 : Clock.t

  (** 10 MHz dedicated to the on-die ADC. *)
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

(** Which oscillator each field carries. *)
val clocks : Clock.t t
