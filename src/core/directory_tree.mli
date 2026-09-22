open! Core

val is_real_directory : string -> bool
val remove : string -> unit
val copy : src:string -> dst:string -> skip:string list -> unit
