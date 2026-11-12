open! Base

(** One single Quartus pin assignment. It ties a single bit of a top level port to a
    single device pin and stores the electrical settings for that pin.

    Note: The module name is singular because each board defines its own nested [Pins].
    If this were named [Pins], it would be shadowed inside every board's definition.

    No board sets [current_strength] or [slew_rate]. A compile for the 10M50 and one for
    the EP4CE115 applied every [Current_strength] value and slew rates 0, 1 and 2 as
    written, with none in the fitter's Ignored Assignments. *)

module Current_strength : sig
  type t =
    | Ma_2
    | Ma_4
    | Ma_8
    | Ma_12
    | Ma_16
  [@@deriving sexp_of, compare, equal, enumerate]

  (** The value of the CURRENT_STRENGTH_NEW assignment, e.g. ["8MA"]. *)
  val to_qsf_string : t -> string
end

type t =
  { port : string (** The port name in the generated Verilog in lowercase. *)
  ; index : int option (** The bit index, or [None] if for a scalar port. *)
  ; location : string (** The device pin, e.g., ["PIN_C14"]. *)
  ; io_standard : Io_standard.t
    (** Required on every pin. Quartus gives an unassigned pin 2.5 V, ignoring the
        project-wide default, and a 2.5 V pin in a bank of 3.3 V pins fails the fit with
        Error (169026) since banks must be the same. *)
  ; current_strength : Current_strength.t option
  ; slew_rate : int option
  }
[@@deriving sexp_of, compare, equal]

(** The name Quartus uses for the assignment target. E.g., ["hex0[3]"] for one bit of a
    bus, ["clock_50"] for a scalar. *)
val name : t -> string

(** Reduces a pin location to its bare form, for example ["A8"]. Accepts the .qsf form
    ["PIN_A8"] and the .pin file form ["A8"], in any upper/lower case, with surrounding
    whitespace. Should only ever compare locations after normalising both with this
    function. *)
val normalise_location : string -> string

(** The pin's whole port as a get_ports pattern for an .sdc file: ["sw[*]"] for a bus,
    ["clock_50"] for a scalar. *)
val port_pattern : t -> string

(** [port_pattern] of each pin with duplicates removed, listed in order of first
    appearance. A bus gives one entry. *)
val port_patterns : t list -> string list

(** Builds every pin of a bus. [locations] is least significant bit first. Indices count
    up from [first_index] which defaults to 0.

    Some vendor buses don't start at bit zero. E.g., the DE10-Lite accelerometer
    interrupts are g_sensor_int[1] and g_sensor_int[2]. *)
val bus
  :  port:string
  -> io_standard:Io_standard.t
  -> ?current_strength:Current_strength.t
  -> ?slew_rate:int
  -> ?first_index:int
  -> string list
  -> t list

(** Builds the pin for a one-bit port. *)
val scalar
  :  port:string
  -> io_standard:Io_standard.t
  -> ?current_strength:Current_strength.t
  -> ?slew_rate:int
  -> string
  -> t

(** Returns the .qsf lines for the assignment. The location and I/O standard lines are
    first, followed by one line for each optional setting that is present. *)
val to_qsf_lines : t -> string list
