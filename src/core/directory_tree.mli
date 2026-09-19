(* directory_tree.mli *)
open! Core

(** Recursive directory operations, used by the seed sweep in [Toolchain] and by nothing
    else.

    Private to the library. There is nothing Intel-specific or Quartus-specific here, so
    this is the kind of thing that leaves as soon as an equivalent turns up in a package
    already depended on. Keeping it unexported means that can happen without breaking
    anyone. *)

(** True for a directory, false for a symlink pointing at one and for anything the process
    cannot stat. *)
val is_real_directory : string -> bool

(** Deletes [path] and everything below it. A path that does not exist is not an error. A
    symlink is unlinked rather than followed, so a link into a tree outside [path] leaves
    that tree alone. *)
val remove : string -> unit

(** Copies the contents of [src] into [dst], creating [dst] and any missing parent. Names
    in [skip] are left out of the top level only, so a directory whose name is skipped at
    the root is still copied where it appears further down. *)
val copy : src:string -> dst:string -> skip:string list -> unit
