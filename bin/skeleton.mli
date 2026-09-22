open! Core

val check_project_name : string -> unit Or_error.t
val project_name_of_directory : string -> string Or_error.t
val files : Board_entry.t -> project:string -> (string * string) list
val write : dir:string -> (string * string) list -> unit Or_error.t
