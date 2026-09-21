(* qsf.mli *)
open! Core

(** The pin assignments in a Quartus settings file, such as a vendor reference project or
    a user's own [.qsf].

    Two lines are read. [set_location_assignment PIN_Y2 -to CLOCK_50] gives a location,
    and [set_instance_assignment -name IO_STANDARD "3.3-V LVTTL" -to CLOCK_50] gives its
    standard, quoted or not. Every other line is counted in [ignored]: global
    assignments, [.qip] references, and instance assignments other than [IO_STANDARD],
    including [CURRENT_STRENGTH_NEW] and [SLEW_RATE]. *)

type t =
  { pins : Pin.t list
    (** One per assigned location, sorted by port and then by index. Port names are
        lowercased and a name of the form [ledr[3]] is split into port and index. *)
  ; ignored : (string * int) list
    (** Lines not read, counted by their first word (e.g. [set_global_assignment]),
        sorted by that word. Blank lines and comments are not counted. *)
  }
[@@deriving sexp_of]

(** Reads the assignments out of the lines of a [.qsf]. Fails if a location has no
    [IO_STANDARD], since Quartus defaults such a pin to 2.5 V. A location or standard
    assigned twice takes the last value, as Quartus does. *)
val parse : string list -> t Or_error.t

(** [parse] on the lines of [file]. *)
val load : string -> t Or_error.t

module Difference : sig
  module Assignment : sig
    type t =
      { location : string
      ; io_standard : Io_standard.t
      }
    [@@deriving sexp_of, equal]
  end

  (** Pins are named as [Pin.name] names them, e.g. [sw[3]]. *)
  type t =
    | Assigned_more_than_once of string (** The pin table assigns this pin twice. *)
    | Not_in_reference of string
    | Missing_from_board of string
    (** Expected of a board with peripherals it does not wire up yet, since a port no
        RTL drives needs no assignment. *)
    | Disagrees of
        { pin : string
        ; board : Assignment.t
        ; reference : Assignment.t
        }
  [@@deriving sexp_of]
end

(** Compares a board's pin table against [t], by location and I/O standard. Empty when
    the two agree. Duplicates come first, then the rest in order of pin name. *)
val diff : t -> Pin.t list -> Difference.t list
