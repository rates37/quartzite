open! Core
open Hardcaml

module Stimulus : sig
  type change =
    { cycle : int
    ; port : string
    ; value : Bits.t
    }
  [@@deriving sexp_of]

  type t =
    { initial : (string * Bits.t) list
    ; changes : change list
    ; cycles : int
    }
  [@@deriving sexp_of]

  val empty : t
end

module Make (_ : Board_intf.S) : sig
  module Stimulus = Stimulus

  val testbench_name : project:string -> string
  val testbench : project:string -> Stimulus.t -> string
  val script : ?sources:string list -> project:string -> unit -> string

  val emit
    :  ?sources:string list
    -> dir:string
    -> project:string
    -> Stimulus.t
    -> string list
end
