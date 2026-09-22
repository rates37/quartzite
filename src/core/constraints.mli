open! Base

module Make (_ : Board_intf.S) : sig
  val qsf : ?build_inputs:Build_inputs.t -> project:string -> top:string -> unit -> string
  val sdc : ?build_inputs:Build_inputs.t -> unit -> string
  val qpf : project:string -> quartus_version:string -> string

  val write_all
    :  ?build_inputs:Build_inputs.t
    -> dir:string
    -> project:string
    -> top:string
    -> quartus_version:string
    -> unit
    -> unit
end
