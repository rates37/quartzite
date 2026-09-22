open! Core

type t

type usage =
  { used : int
  ; available : int option
  }
[@@deriving sexp, equal]

type resources =
  { logic_elements : usage
  ; registers : usage
  ; memory_bits : usage
  ; multipliers : usage
  ; pins : usage
  ; plls : usage
  }
[@@deriving sexp, equal]

type timing =
  { clock : string
  ; fmax_mhz : float option
  ; restricted_fmax_mhz : float option
  ; setup_slack_ns : float option
  ; hold_slack_ns : float option
  }
[@@deriving sexp, equal]

type path =
  { clock : string
  ; corner : string
  ; kind : [ `Setup | `Hold ]
  ; from_ : string
  ; to_ : string
  ; slack_ns : float
  }
[@@deriving sexp_of, equal]

type entity_usage =
  { entity : string
  ; logic_elements : int
  ; registers : int
  ; memory_bits : int
  }
[@@deriving sexp_of, equal]

type pin_assignment =
  { name : string
  ; location : string
  ; direction : string
  ; io_standard : Io_standard.t option
  ; io_bank : string option
  ; user_assigned : bool
  }
[@@deriving sexp_of, equal]

val of_output_dir : ?db_dir:string -> ?project:string -> string -> t Or_error.t
val timing_of_output_dir : ?db_dir:string -> ?project:string -> string -> t Or_error.t

val of_strings
  :  ?map:string
  -> ?pin:string
  -> ?fitter:string
  -> timing:string
  -> unit
  -> t Or_error.t

val resources : t -> resources
val resource_fields : (string * (resources -> usage)) list
val timing : t -> timing list
val worst_paths : ?count:int -> t -> path list
val usage_by_entity : t -> entity_usage list
val pin_assignments : t -> pin_assignment list
val pin_assignments_of_string : string -> pin_assignment list
val unconstrained_paths : t -> string list
val messages : t -> Quartus_message.t list
val messages_at_least : t -> Quartus_message.severity -> Quartus_message.t list
val assert_no_unexpected_messages : t -> policy:Message_policy.t -> unit
val assert_messages_allowed : Quartus_message.t list -> policy:Message_policy.t -> unit
val assert_meets_timing : t -> unit
val assert_fully_constrained : t -> unit
val assert_pins_honoured : t -> Pin.t list -> unit
val assert_fits_within : t -> Capacity.t -> unit
val assert_fits_within_fraction : t -> fraction:float -> unit
val assert_capacity_matches : t -> Capacity.t -> unit
val to_string_hum : ?policy:Message_policy.t -> t -> string
