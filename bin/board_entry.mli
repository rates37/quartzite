open! Core
open Quartzite

type t =
  { id : string
  ; library : string
  ; module_path : string
  ; board : (module Board_intf.S)
  }

val find : t list -> string -> t Or_error.t
val with_ordering_code : t list -> string -> t list
val with_jtag_idcode : t list -> int -> t list
