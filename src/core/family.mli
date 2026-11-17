open! Base

(** An FPGA device family.

    There is no [Other] constructor. A new family needs a new [Device_intf.S] under
    src/devices regardless, and adding the constructor in the same change keeps every
    family string in this module.

    Every family except [Cyclone_10_lp] has been through a Quartus 18.1 compile, and its
    simulation netlist uses the atoms in its [simulation_library]. [Cyclone_iv_gx] uses
    [cycloneiv_*] atoms, not the [cycloneive_*] ones of [Cyclone_iv_e].

    TODO: [Cyclone_10_lp]'s strings come from Intel's documentation. Quartus cannot open
    a project with an unrecognised FAMILY, so a wrong string fails the build. *)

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
