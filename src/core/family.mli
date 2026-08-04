(* family.mli *)
open! Base

(** An Intel/Altera device family.

    There is no [Other] case on purpose. Supporting a new family means writing a new
    [Device_intf.S] under src/devices anyway, so adding a constructor at the same time
    costs nothing and keeps the family strings in one place.

    FPGA families only. The MAX II/V CPLDs on some DE-series boards are system
    controllers, not the chip you program, so they don't belong here.

    TODO: only [Max_10] has actually been through Quartus. The other strings are written
    from the documentation and haven't been checked against a real project, so treat them
    as unverified until a board using one exists. Getting one wrong isn't subtle, though:
    Quartus refuses to open a project whose FAMILY it doesn't recognise. *)

type t =
  | Max_10
  | Cyclone_iv_e
  | Cyclone_iv_gx
  | Cyclone_10_lp
  | Cyclone_v
[@@deriving sexp_of, compare, equal, enumerate]

(** The exact string Quartus' FAMILY assignment expects, e.g. "Cyclone IV E". Quartus
    won't open a project whose FAMILY it doesn't recognise, so these are written out by
    hand rather than derived from the constructor names. *)
val to_string : t -> string

(** For reading the FAMILY line out of an existing .qsf. Errors on anything unrecognised
    instead of guessing. *)
val of_string : string -> t Or_error.t
