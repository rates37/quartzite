open! Base
open Hardcaml

module type S = sig
  val primitive : string
  val num_blocks : int
  val num_channels : int
  val resolution_bits : int
  val max_sample_rate_hz : int
  val clock_range_hz : int * int

  module I : sig
    type 'a t =
      { clock : 'a
      ; clear : 'a
      ; channel : 'a
      ; start : 'a
      }

    include Interface.S with type 'a t := 'a t
  end

  module O : sig
    type 'a t =
      { sample : 'a
      ; channel : 'a
      ; valid : 'a
      }

    include Interface.S with type 'a t := 'a t
  end

  val pins : Pin.t list
  val create : Scope.t -> Signal.t I.t -> Signal.t O.t
end
