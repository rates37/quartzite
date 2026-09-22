open! Core

val describe_host : osrelease:string option -> wsl_distro:string option -> string
val run : Board_entry.t list -> ?quartus_root:string -> dir:string -> unit -> bool
