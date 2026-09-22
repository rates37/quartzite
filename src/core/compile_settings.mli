open! Base

module Optimisation_mode : sig
  type t =
    | Balanced
    | High_performance_effort
    | Aggressive_performance
    | Aggressive_area
    | High_power_effort
    | Aggressive_power
  [@@deriving sexp_of, equal, enumerate]

  val to_qsf_value : t -> string
end

module Fitter_effort : sig
  type t =
    | Auto
    | Standard
  [@@deriving sexp_of, equal, enumerate]

  val to_qsf_value : t -> string
end

val optimisation_mode : Optimisation_mode.t -> Build_inputs.t
val fitter_effort : Fitter_effort.t -> Build_inputs.t
val register_retiming : bool -> Build_inputs.t
val physical_synthesis : bool -> Build_inputs.t
val auto_global_clock : bool -> Build_inputs.t

val to_build_inputs
  :  ?optimisation_mode:Optimisation_mode.t
  -> ?fitter_effort:Fitter_effort.t
  -> ?register_retiming:bool
  -> ?physical_synthesis:bool
  -> ?auto_global_clock:bool
  -> ?seed:int
  -> unit
  -> Build_inputs.t
