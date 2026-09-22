open! Base
open Hardcaml
open Quartzite

module Oscillator : sig
  val clk1 : Clock.t
  val clk2 : Clock.t
  val clk3 : Clock.t
  val all : Clock.t list
end

type 'a t =
  { clk2 : 'a
  ; clk3 : 'a
  }
[@@deriving sexp_of]

include Interface.S with type 'a t := 'a t

val clocks : Clock.t t
