open! Core

type severity =
  | Info
  | Extra_info
  | Warning
  | Critical_warning
  | Error
[@@deriving sexp, compare, equal]

type t =
  { severity : severity
  ; code : int
  ; symbol : string
  ; tool : string
  ; text : string
  }
[@@deriving sexp_of, compare, equal]

val of_qmsg_file : string -> t list Or_error.t
val of_db_dir : ?project:string -> string -> t list Or_error.t
val to_string_hum : t -> string
