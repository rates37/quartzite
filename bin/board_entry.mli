open! Core
open Quartzite

(** A board the command line can refer to, and what [init] needs to write a project for it. *)
type t =
  { id : string (** The value [-board] takes, e.g., "de10_lite". *)
  ; library : string
  ; module_path : string
  ; board : (module Board_intf.S)
  }

(** Finds the entry whose [id] is [name]. The error lists every id. *)
val find : t list -> string -> t Or_error.t

(** Filters to the entries whose board has the ordering code [device], e.g.,
    "10M50DAF484C7G", as the DEVICE line of a .qsf writes it. Ignores case. *)
val with_ordering_code : t list -> string -> t list

(** Filters to the entries whose part has the JTAG IDCODE [idcode], as jtagconfig reports
    it. Compares with [Toolchain.Cable.same_part], which ignores the revision bits.

    An IDCODE identifies the die, not the package or speed grade, and parts in different
    families can share one, so several boards can match. jtagconfig's device name does not
    help: e.g., it calls a DE2-115's EP4CE115 "10CL120(Y|Z)/EP3C120/..". *)
val with_jtag_idcode : t list -> int -> t list
