open! Core

module Status : sig
  type t =
    | Unchanged
    | Modified
    | Missing
  [@@deriving sexp_of, equal]
end

type t

val file_name : string
val write : dir:string -> files:string list -> unit
val load : dir:string -> t Or_error.t
val entries : t -> dir:string -> (string * Status.t) list
