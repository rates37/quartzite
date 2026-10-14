open! Core

(** The project [quartzite init] writes: a design, its executable, a simulation test, and
    the dune rule that runs Quartus. It builds, tests, compiles and programs with no
    edits. *)

(** Checks that [name] works as both the design's dune library and its OCaml module: a
    lowercase letter, then lowercase letters, digits and underscores. Refuses names that
    collide with a library the project links, e.g., "main" or "hardcaml". *)
val check_project_name : string -> unit Or_error.t

(** Derives a project name from [directory]'s base name, lowercased, with anything but a
    letter or digit turned into an underscore. Checked with [check_project_name], so an
    error suggests [-project]. *)
val project_name_of_directory : string -> string Or_error.t

(** Returns each file's path relative to the project directory, and its contents. *)
val files : Board_entry.t -> project:string -> (string * string) list

(** Writes [files] into [dir], creating it and any subdirectory a path names. Refuses a
    [dir] that exists and is not empty so nothing is overwritten. *)
val write : dir:string -> (string * string) list -> unit Or_error.t
