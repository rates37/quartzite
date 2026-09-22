open! Base
open Hardcaml

module type S = sig
  val primitive : string
  val max_outputs : int
  val input_range_hz : int * int

  module Output : sig
    type t =
      { frequency_hz : int
      ; phase_degrees : float
      ; duty_cycle_percent : int
      }
    [@@deriving sexp_of, equal]

    val create
      :  ?phase_degrees:float
      -> ?duty_cycle_percent:int
      -> frequency_hz:int
      -> unit
      -> t
  end

  module Config : sig
    type t [@@deriving sexp_of]

    val default_tolerance_ppm : int
    val pfd_range_hz : int * int
    val vco_range_hz : int * int

    val create
      :  ?tolerance_ppm:int
      -> input:Clock.t
      -> outputs:Output.t list
      -> unit
      -> t Or_error.t

    val input : t -> Clock.t
    val outputs : t -> Output.t list
    val multiply_by : t -> int
    val divide_by : t -> int
    val vco_hz : t -> float
    val post_scale_counters : t -> int list
    val factors : t -> (int * int) list
    val actual_frequencies_hz : t -> float list
    val error_ppm : t -> float list
    val output_clocks : t -> Clock.t list
    val parameters : t -> Parameter.t list
  end

  type t =
    { clocks : Signal.t list
    ; locked : Signal.t
    ; domains : Domain.t list
    }

  val create
    :  ?instance:string
    -> Scope.t
    -> Config.t
    -> clock:Signal.t
    -> areset:Signal.t
    -> t

  module Sim : sig
    val lock_cycles : int
    val create : Config.t -> clock:Signal.t -> areset:Signal.t -> t
  end
end
