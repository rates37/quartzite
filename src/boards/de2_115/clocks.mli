open! Base
open Hardcaml
open Quartzite

(** The DE2-115's clock inputs.

    Read the secondary clocks as [i.other_clocks.clk2] and [i.other_clocks.clk3].
    These domains have no reset, and [clear] belongs to the primary clock. A signal
    crossing between domains needs a synchroniser. *)

module Oscillator : sig
  (** 50 MHz on CLOCK_50 (the board's [primary_clock]). *)
  val clk1 : Clock.t

  (** 50 MHz on CLOCK2_50. *)
  val clk2 : Clock.t

  (** 50 MHz on CLOCK3_50. *)
  val clk3 : Clock.t

  (** All three clocks in the order the board declares them. *)
  val all : Clock.t list
end

type 'a t =
  { clk2 : 'a
  ; clk3 : 'a
  }
[@@deriving sexp_of]

include Interface.S with type 'a t := 'a t

(** The clock input behind each field. *)
val clocks : Clock.t t
