(* manifest.mli *)
open! Core

(** What quartzite generated in a project directory, and a digest of each file as it was
    written, so deleting the project files later can leave anything else alone.

    [Project.emit] writes one. [Toolchain.clean] reads it: a file whose digest still
    matches is one nobody has touched since it was generated, and a file the user edited by
    hand, or put there themselves, is not in the manifest or no longer matches it.

    The file is plain text beside the project files: comment lines starting with #, then
    one line per file, an MD5 digest and the file's name relative to the project directory.
    Quartus does not read it. *)

module Status : sig
  type t =
    | Unchanged (** The file is there and its contents are what was written. *)
    | Modified (** The file is there and its contents have changed since. *)
    | Missing (** The file has been deleted since. *)
  [@@deriving sexp_of, equal]
end

type t

(** The manifest's own name, relative to the project directory. *)
val file_name : string

(** Digests each of [files], taken relative to [dir], and writes the manifest into [dir],
    replacing one already there. A file that cannot be read is left out: the manifest says
    what may be deleted, so a file it cannot vouch for belongs nowhere in it. *)
val write : dir:string -> files:string list -> unit

(** Reads the manifest in [dir]. An error if there is none, or if a line does not parse. *)
val load : dir:string -> t Or_error.t

(** Every file the manifest lists, in the order it was written, against what is in [dir]
    now. *)
val entries : t -> dir:string -> (string * Status.t) list
