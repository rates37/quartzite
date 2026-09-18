(* pin.mli *)
open! Base

(** One Quartus pin assignment: a single bit of an RTL port tied to a physical device pin,
    plus the electrical settings that pin needs.

    Most of this is well covered. [Test_pins] checks the DE10-Lite's whole table against
    Intel's reference project, and a real compile has placed all 73 of its pins with the
    right I/O standards, so [bus], [scalar], [name] and the location and IO_STANDARD lines
    from [to_qsf_lines] are known to work.

    TODO: [current_strength] and [slew_rate] are not. Their .qsf lines are unit-tested for
    text, but no board sets either, so Quartus has never actually parsed one and the
    assignment names are only as good as the documentation they came from. Same for the
    [Io_standard] constructors beyond the two the DE10-Lite uses.

    The name is singular because a value holds exactly one assignment. It also avoids a
    clash: boards have their own nested [Pins] module, which would shadow a library module
    of the same name inside every board definition. *)

module Current_strength : sig
  type t =
    | Ma_2
    | Ma_4
    | Ma_8
    | Ma_12
    | Ma_16
  [@@deriving sexp_of, compare, equal, enumerate]

  (** The string the CURRENT_STRENGTH_NEW assignment expects, e.g. "8MA". *)
  val to_qsf_string : t -> string
end

type t =
  { port : string (** Lowercase, to match the Verilog port name Hardcaml emits. *)
  ; index : int option (** Bit index, or [None] for a scalar port. *)
  ; location : string (** e.g. "PIN_C14". *)
  ; io_standard : Io_standard.t
    (** Required, and deliberately not something you can set once globally for the
            project. Quartus defaults an unassigned pin to 2.5 V rather than to whatever
            the project-wide setting says, and a 2.5 V pin sharing an I/O bank with 3.3 V
            pins makes the design unfittable. *)
  ; current_strength : Current_strength.t option
  ; slew_rate : int option
  }
[@@deriving sexp_of, compare, equal]

(** What Quartus calls this assignment: "hex0[3]", or just "clock_50" for a scalar. *)
val name : t -> string

(** Normalises a device pin location to its bare form: "A8". Accepts the .qsf spelling,
    "PIN_A8", and the .pin file spelling, "A8", in either case and with surrounding
    whitespace. Compare two locations by their normalised forms. *)
val normalise_location : string -> string

(** The whole port written as a get_ports pattern: "sw[*]" for one bit of a bus,
    "clock_50" for a scalar. Used when building .sdc port lists. *)
val port_pattern : t -> string

(** [port_pattern] of every pin, deduplicated and in first-seen order, so a bus turns into
    one entry rather than one per bit. *)
val port_patterns : t list -> string list

(** Builds a whole bus at once, which is how board pin tables are actually written.
    [locations] is LSB first and indices count up from [first_index] (0 by default).

    [first_index] is there because not every vendor bus starts at zero. The DE10-Lite's
    accelerometer interrupts are g_sensor_int[1] and g_sensor_int[2]. *)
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

(** The .qsf lines for this assignment: a location, an I/O standard, and one more line for
    each optional setting. Used by [Constraints]. *)
val to_qsf_lines : t -> string list
