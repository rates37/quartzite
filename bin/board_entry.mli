(* board_entry.mli *)
open! Core
open Quartzite

(** A board that the command line can name, with what [init] needs to write a project for
    it. A board module carries neither its dune library nor its OCaml path, so the entry
    states both. *)

type t =
  { id : string (** What [-board] takes, e.g. "de10_lite". *)
  ; library : string (** The dune library, e.g. "quartzite.de10_lite". *)
  ; module_path : string (** The module a design applies [Design.Make] to. *)
  ; board : (module Board_intf.S)
  }

(** The entry whose [id] is [name]. The error lists every id there is. *)
val find : t list -> string -> t Or_error.t

(** Entries whose board has the ordering code [device], e.g. "10M50DAF484C7G", as the
    DEVICE line of a .qsf spells it. Compared ignoring case. *)
val with_ordering_code : t list -> string -> t list

(** Entries whose part has the JTAG IDCODE [idcode], as jtagconfig reports it for a device
    on the chain. Compared with [Toolchain.Cable.same_part], which ignores the revision
    bits.

    An IDCODE names the die, not the package or speed grade, and parts in different
    families can share one, so more than one board can match. jtagconfig's device name is
    no use here: it names a DE2-115's EP4CE115 "10CL120(Y|Z)/EP3C120/..". *)
val with_jtag_idcode : t list -> int -> t list
