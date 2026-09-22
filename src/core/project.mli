open! Base

module Make (B : Board_intf.S) : sig
  val top_name : string

  val emit
    :  Rtl_generator.Make(B).User_application.create_fn
    -> dir:string
    -> project:string
    -> quartus_version:string
    -> Build_inputs.t

  val emitted_files : project:string -> Build_inputs.t -> string list

  val main
    :  ?quartus_version:string
    -> ?message_policy:Message_policy.t
    -> Rtl_generator.Make(B).User_application.create_fn
    -> unit

  val main_simple
    :  ?quartus_version:string
    -> ?message_policy:Message_policy.t
    -> (Hardcaml.Signal.t Rtl_generator.Make(B).User_application.I.t
        -> Hardcaml.Signal.t Rtl_generator.Make(B).User_application.O.t)
    -> unit
end
