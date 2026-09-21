(* family.mli *)
open! Base

(** An Intel/Altera device family.

    There is no [Other] case on purpose. Supporting a new family means writing a new
    [Device_intf.S] under src/devices, so adding a constructor at the same time
    costs nothing and keeps the family strings in one place.

    FPGA families only.

    TODO: only [Max_10] and [Cyclone_iv_e] have been through Quartus. The other strings
    are written from the documentation and haven't been checked against a real project,
    so treat them as unverified until a board using one exists.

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

(** The Verilog simulation library holding the family's device atoms, e.g.
    "fiftyfivenm_ver" for MAX 10. A design instantiating altpll or altsyncram elaborates
    into these primitives, so a vendor simulation has to be given the library with
    vsim -L.

    ModelSim-Intel ships them precompiled under modelsim_ase/altera/verilog and maps each
    one in its modelsim.ini, so no library has to be built first. Every name below is
    mapped in the 18.1 modelsim.ini, and the two families with a board here have each had
    an altpll simulated against theirs. *)
val simulation_library : t -> string

(** For reading the FAMILY line out of an existing .qsf. Errors on anything unrecognised. *)
val of_string : string -> t Or_error.t
