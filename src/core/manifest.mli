open! Core

(** A record of the files quartzite wrote into a project directory, with an MD5 of each as
    it was written. [Toolchain.clean] deletes the files whose digest still matches and
    leaves everything else in the directory alone, so a file the user edited or added
    survives and isn't inadvertently lost.

    [Project.emit] writes one. It is plain text beside the project files: comment lines
    starting with #, then one line per file holding a digest and a name relative to the
    project directory. *)

module Status : sig
  type t =
    | Unchanged (** The file is there and its contents are what was written. *)
    | Modified (** The file is there and its contents have changed since. *)
    | Missing (** The file has been deleted since. *)
  [@@deriving sexp_of, equal]
end

type t

(** The manifest's name relative to the project directory. *)
val file_name : string

(** Digests each of [files], relative to [dir], and writes the manifest into [dir],
    replacing one already there. *)
val write : dir:string -> files:string list -> unit

(** Reads the manifest in [dir]. Returns an error when the directory has none. *)
val load : dir:string -> t Or_error.t

(** Every file the manifest lists, in the order it was written, against what is
    currently in [dir] now. *)
val entries : t -> dir:string -> (string * Status.t) list
