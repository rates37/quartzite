open! Base
open Hardcaml

module Make (B : Board_intf.S) : sig
  module I : sig
    type 'a t =
      { clock : 'a
      ; clear : 'a
      ; other_clocks : 'a B.Clocks.t
      ; switches : 'a B.Switches.t
      ; buttons : 'a B.Keys.t
      ; peripherals : 'a B.Peripherals.I.t
      }
    [@@deriving sexp_of]

    include Interface.S with type 'a t := 'a t
  end

  module O : sig
    type 'a t =
      { leds : 'a B.Leds.t
      ; seven_segment : 'a Seven_segment.t list
      ; peripherals : 'a B.Peripherals.O.t
      }
    [@@deriving sexp_of]

    include Interface.S with type 'a t := 'a t
  end

  val empty_output : Signal.t O.t

  type create_fn = Scope.t -> Signal.t I.t -> Signal.t O.t

  val hierarchical : ?name:string -> create_fn -> create_fn
end
