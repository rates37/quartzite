open! Core

type t =
  { pins : Pin.t list
  ; ignored : (string * int) list
  }
[@@deriving sexp_of]

val parse : string list -> t Or_error.t
val load : string -> t Or_error.t

module Difference : sig
  module Assignment : sig
    type t =
      { location : string
      ; io_standard : Io_standard.t
      }
    [@@deriving sexp_of, equal]
  end

  type t =
    | Assigned_more_than_once of string
    | Not_in_reference of string
    | Missing_from_board of string
    | Disagrees of
        { pin : string
        ; board : Assignment.t
        ; reference : Assignment.t
        }
  [@@deriving sexp_of]
end

val diff : t -> Pin.t list -> Difference.t list
