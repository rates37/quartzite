open! Base

module Current_strength : sig
  type t =
    | Ma_2
    | Ma_4
    | Ma_8
    | Ma_12
    | Ma_16
  [@@deriving sexp_of, compare, equal, enumerate]

  val to_qsf_string : t -> string
end

type t =
  { port : string
  ; index : int option
  ; location : string
  ; io_standard : Io_standard.t
  ; current_strength : Current_strength.t option
  ; slew_rate : int option
  }
[@@deriving sexp_of, compare, equal]

val name : t -> string
val normalise_location : string -> string
val port_pattern : t -> string
val port_patterns : t list -> string list

val bus
  :  port:string
  -> io_standard:Io_standard.t
  -> ?current_strength:Current_strength.t
  -> ?slew_rate:int
  -> ?first_index:int
  -> string list
  -> t list

val scalar
  :  port:string
  -> io_standard:Io_standard.t
  -> ?current_strength:Current_strength.t
  -> ?slew_rate:int
  -> string
  -> t

val to_qsf_lines : t -> string list
