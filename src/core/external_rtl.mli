open! Base
open Hardcaml

module Source : sig
  type t

  val generated : name:string -> contents:string -> t
  val file : ?name:string -> string -> t
  val copy_only : ?name:string -> string -> t
  val directory : string -> t
  val to_build_inputs : t -> Build_inputs.t
end

module Make (X : sig
    val entity : string
    val sources : Source.t list

    module I : Interface.S
    module O : Interface.S
  end) : sig
  val create
    :  ?instance:string
    -> ?parameters:Parameter.t list
    -> ?simulation_model:(Signal.t X.I.t -> Signal.t X.O.t)
    -> Scope.t
    -> Signal.t X.I.t
    -> Signal.t X.O.t
end
