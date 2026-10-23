open! Base

(** A module the generated pin wrapper instantiates beside the core: a vendor IP that
    drives pins itself, using ports that the core cannot have (e.g., [inout]).

    Each of the module's ports connects to one of:

    - a group of the board's pins, by their port name in the pin table, e.g., ["dram_dq"].
      The wrapper declares the whole group as an [output] or [inout] pin and connects it
      to the module, not to the core. The core's own port for those pins is left
      unconnected, so the board's peripheral for them does nothing.
    - a port the design added to the core with [Core_port], by name.

    A design contributes one through [Build_inputs.wrapper_instance], with the source of
    the module, e.g., a [.qsys] through [External_rtl.Source]. *)

type connection =
  | Pins_output of string (** A pin group the module drives. *)
  | Pins_inout of string (** A pin group the module drives and reads. *)
  | Core of string (** A [Core_port] of the same width. *)
[@@deriving sexp_of, equal]

type t =
  { module_name : string
  ; instance_name : string
  ; ports : (string * connection) list (** The module's port and what it connects to. *)
  }
[@@deriving sexp_of, equal]

(** The pin groups the instance takes, by port name. *)
val pin_ports : t -> string list
