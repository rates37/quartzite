open! Core

(** Recursive directory operations, used by the seed sweep in [Toolchain].

    Private to the library. *)

(** True for a directory. False for a symlink pointing at one, and for anything the process
    cannot stat. *)
val is_real_directory : string -> bool

(** Deletes [path] and everything below it. A path that does not exist is a nop. A
    symlink is unlinked instead of followed, so a link into a tree outside [path] doesn't
    modify that tree. *)
val remove : string -> unit

(** Copies the contents of [src] into [dst], creating [dst] and any missing parent(s).
    Names in [skip] are left out of the top level only, so a directory whose name is
    skipped at the root is still copied where it appears further down. *)
val copy : src:string -> dst:string -> skip:string list -> unit
