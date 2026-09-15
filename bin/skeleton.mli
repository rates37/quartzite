(* skeleton.mli *)
open! Core

(** The project [quartzite init] writes: a design, its executable, a simulation test, and
    the dune rule that runs Quartus. The result builds, tests, compiles and programs with
    no edits. *)

(** Checks [name] can be both the design's dune library and its OCaml module: lowercase,
    starting with a letter, then letters, digits and underscores. Names that collide with a
    library the project links, such as "main" or "hardcaml", are refused. *)
val check_project_name : string -> unit Or_error.t

(** [directory]'s base name, lowercased, with anything but a letter or digit turned into an
    underscore. Checked with [check_project_name], so an error suggests [-project]. *)
val project_name_of_directory : string -> string Or_error.t

(** Each file's path relative to the project directory, and its contents. *)
val files : Board_entry.t -> project:string -> (string * string) list

(** Writes [files] into [dir], creating it and any subdirectory a path names. Refuses a
    [dir] that already exists and is not empty, so nothing is overwritten. *)
val write : dir:string -> (string * string) list -> unit Or_error.t
