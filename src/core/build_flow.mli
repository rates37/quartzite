open! Core

val die : Error.t -> _
val ok_or_die : 'a Or_error.t -> 'a
val find_toolchain : ?hint:string -> unit -> Toolchain.t
val sof : dir:string -> project:string -> string
val or_die_on_raise : (unit -> unit) -> unit
val assert_allowed : Report.t -> policy:Message_policy.t option -> unit

val compile
  :  Toolchain.t
  -> dir:string
  -> project:string
  -> policy:Message_policy.t option
  -> Report.t

val synthesize
  :  Toolchain.t
  -> dir:string
  -> project:string
  -> policy:Message_policy.t option
  -> Quartus_message.t list

val fit
  :  Toolchain.t
  -> dir:string
  -> project:string
  -> policy:Message_policy.t option
  -> Quartus_message.t list

val sta
  :  Toolchain.t
  -> dir:string
  -> project:string
  -> policy:Message_policy.t option
  -> Report.t

val assemble
  :  Toolchain.t
  -> dir:string
  -> project:string
  -> policy:Message_policy.t option
  -> Quartus_message.t list

val early_timing_estimate
  :  Toolchain.t
  -> dir:string
  -> project:string
  -> policy:Message_policy.t option
  -> Report.t

val program
  :  Toolchain.t
  -> sof:string
  -> ?cable:string
  -> ?device_index:int
  -> ?jtag_idcode:int
  -> unit
  -> unit

val flash
  :  Toolchain.t
  -> sof:string
  -> configuration_image:[ `Pof | `Jic of string ]
  -> device:string
  -> ?cable:string
  -> ?device_index:int
  -> ?jtag_idcode:int
  -> unit
  -> unit
