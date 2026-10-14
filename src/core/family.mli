open! Base

(** An FPGA device family.

    There is no [Other] constructor. A new family needs a new [Device_intf.S] under
    src/devices regardless, and adding the constructor in the same change keeps every
    family string in this module.

    TODO: only [Max_10] and [Cyclone_iv_e] have been tested with a Quartus compile. The
    strings for the other three come from Intel's documentation, but are not actually
    tested. Quartus cannot open a project with an unrecognised FAMILY, so a wrong string
    will cause the build to fail. *)

type t =
  | Max_10
  | Cyclone_iv_e
  | Cyclone_iv_gx
  | Cyclone_10_lp
  | Cyclone_v
[@@deriving sexp_of, compare, equal, enumerate]

(** The value of the FAMILY assignment, e.g., ["Cyclone IV E"]. *)
val to_string : t -> string

(** The Verilog simulation library holding the family's device primitives, e.g.,
    ["fiftyfivenm_ver"] for MAX 10. A design that instantiates altpll or altsyncram needs
    this library passed to vsim with -L.

    ModelSim-Intel 18.1 ships each library precompiled and maps it in its modelsim.ini.
    An altpll has been simulated against the MAX 10 and Cyclone IV E libraries. The
    other three names are mapped in modelsim.ini but have not been used yet. *)
val simulation_library : t -> string

(** Parses a FAMILY value read from an existing .qsf. Returns an error for anything
    [to_string] does not produce. *)
val of_string : string -> t Or_error.t
