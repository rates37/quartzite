(* clocks.mli *)
open! Base
open Hardcaml
open Quartzite

(** The DE2-115's clock inputs.

    A design reads these through [User_application.I.other_clocks]: [i.other_clocks.clk2]
    and [i.other_clocks.clk3]. Nothing resets these domains, and [clear] belongs to the
    primary clock, so anything crossing between them needs a synchroniser.

    Written transparently because sealing the record would leave the fields unreachable,
    which defeats the whole point of naming them. *)

module Oscillator : sig
  (** 50 MHz on CLOCK_50, and the board's [primary_clock]. *)
  val clk1 : Clock.t

  (** 50 MHz on CLOCK2_50. *)
  val clk2 : Clock.t

  (** 50 MHz on CLOCK3_50. *)
  val clk3 : Clock.t

  (** All three in the order the board declares them. *)
  val all : Clock.t list
end

type 'a t =
  { clk2 : 'a
  ; clk3 : 'a
  }
[@@deriving sexp_of]

include Interface.S with type 'a t := 'a t

(** Which clock input each field carries. *)
val clocks : Clock.t t
