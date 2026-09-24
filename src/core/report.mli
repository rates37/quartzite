open! Core

(** Reads what Quartus wrote about a compile, so a build can be checked.

    Quartus writes every report in the same ASCII table format, so this parses the table
    and the rest looks up rows in it. *)

type t

(** One row of the fitter summary. The fitter writes most rows as somthing like 
    "113 / 49,760 ( < 1 % )" and a few, "Total registers" among them, as a bare
    count. [available] is [None] for those. *)
type usage =
  { used : int
  ; available : int option
  }
[@@deriving sexp, equal]

(** Normalised because the families do not all agree on names. Cyclone IV counts logic elements
    and Cyclone V counts ALMs, and whatever the report calls it lands in [logic_elements]. *)
type resources =
  { logic_elements : usage
  ; registers : usage
  ; memory_bits : usage
  ; multipliers : usage
  ; pins : usage
  ; plls : usage
  }
[@@deriving sexp, equal]

(** What the analyser reported about one clock. Every figure is an option, and [None]
    means the report didn't include it. *)
type timing =
  { clock : string
  ; fmax_mhz : float option
  ; restricted_fmax_mhz : float option
  ; setup_slack_ns : float option
    (** The worst across every corner in the report. *)
  ; hold_slack_ns : float option
  }
[@@deriving sexp, equal]

(** One timing path as the .sta.rpt reports: a register or port at each end and the slack at
    one corner. The node names are from the post-fit netlist, so unnamed Hardcaml signals
    appear like [_74[6]]. *)
type path =
  { clock : string
  ; corner : string
  ; kind : [ `Setup | `Hold ]
  ; from_ : string
  ; to_ : string
  ; slack_ns : float
  }
[@@deriving sexp_of, equal]

(** From the synthesis report. The numbers include everything below the entity, so the
    top level's figures are the whole design's. *)
type entity_usage =
  { entity : string
  ; logic_elements : int
  ; registers : int
  ; memory_bits : int
  }
[@@deriving sexp_of, equal]

(** One line of the .pin file, which is the record of what every pin of the package became.
    Unused, reserved and dedicated pins are in there too, and [user_assigned] separates
    them. *)
type pin_assignment =
  { name : string (** e.g., "ledr[0]", or "RESERVED_INPUT" for unused pins. *)
  ; location : string (** e.g., "A8". .pin file writes no "PIN_" prefix, unlike .qsf. *)
  ; direction : string (** "input", "output", "bidir", "power", "gnd", or empty. *)
  ; io_standard : Io_standard.t option (** Absent for a pin carrying no signal. *)
  ; io_bank : string option (** E.g., MAX 10 has banks 1A and 1B. *)
  ; user_assigned : bool (** The file's "User Assignment" column. *)
  }
[@@deriving sexp_of, equal]

(** {1 Reading a report} *)

(** Reads the .sta.rpt and .fit.rpt from a Quartus output_files directory, and the .map.rpt
    and .pin file from the same directory if they are there.

    [project] selects the reports to read, exactly PROJECT.sta.rpt and PROJECT.fit.rpt.

    The structured messages are in the project's db/ directory, not in output_files/, so they
    are read only when [db_dir] says where that is. Without it, [messages] falls back to the
    report text, which has less information. [project] also picks one project's .qmsg files. *)
val of_output_dir : ?db_dir:string -> ?project:string -> string -> t Or_error.t

(** [of_output_dir] for a directory the fitter may not have written to. The .sta.rpt is
    required and everything else is read only when present.

    This is what [Toolchain.sta] reads. quartus_sta on its own rewrites the .sta.rpt and
    touches no other report, and an early timing estimate writes no fitter report.

    With no .fit.rpt every resource figure is absent, so [assert_fits_within],
    [assert_fits_within_fraction] and [assert_capacity_matches] have nothing to compare and
    raise. *)
val timing_of_output_dir : ?db_dir:string -> ?project:string -> string -> t Or_error.t

(** Parses report text directly, for testing a parser change against a report already in
    hand. Tests read committed fixtures this way and thus don't need a Quartus install to
    run tests. Leaving out [fitter] gives the same empty resource figures as a directory
    with no .fit.rpt. *)
val of_strings
  :  ?map:string
  -> ?pin:string
  -> ?fitter:string
  -> timing:string
  -> unit
  -> t Or_error.t

(** {1 What it read} *)

val resources : t -> resources

(** The six resources of a fitter summary with the name each is printed under, in the order
    [to_string_hum] prints them. *)
val resource_fields : (string * (resources -> usage)) list

(** One entry per clock. Empty if the design has no clocked logic. *)
val timing : t -> timing list

(** The [count] tightest paths in the report, worst first, across every clock, corner and
    kind. Defaults to five.

    Empty unless the .sta.rpt carried the per-path panels. Quartus writes those only with
    TIMEQUEST_REPORT_WORST_CASE_TIMING_PATHS on, which [Constraints.qsf] sets. *)
val worst_paths : ?count:int -> t -> path list

(** Logic and registers per module from the .map.rpt, one entry per node of the compilation
    hierarchy in report order, so the top level comes first. A design synthesised as one
    module has one entry. Wrap a design in [User_application.hierarchical] to see its parts
    separately. *)
val usage_by_entity : t -> entity_usage list

(** Every pin of the package from the .pin file, unused and reserved ones included, in file
    order. *)
val pin_assignments : t -> pin_assignment list

(** The same parse on a .pin file alone, for a caller that has one and no reports with it.
    Returns the empty list for text with no pin-out table in it. *)
val pin_assignments_of_string : string -> pin_assignment list

(** Whatever the timing analyser did not check, as "property (setup n, hold n)". *)
val unconstrained_paths : t -> string list

(** Everything Quartus recorded about the compile, from the .qmsg files [of_output_dir]
    was told to read.

    A report with no .qmsg behind it falls back to the lines beginning "Critical Warning" in
    the .rpt text. The fallback carries the severity, the code from the "Critical Warning
    (169026):" prefix, and the text. A line with no code in it gets code 0. *)
val messages : t -> Quartus_message.t list

(** [messages] filtered to a severity and above, in the same order. *)
val messages_at_least : t -> Quartus_message.severity -> Quartus_message.t list

(** {1 Gates}

    Each of these raises, so a build script states its requirements as a list of calls and the
    first failure names the figures it read. *)

(** Raises if any message fails [policy], naming the offenders, the reason of any rule that
    promoted one, and their codes, so each can be looked up and the policy updated in the
    same change.

    Every message is judged, not only those at warning severity and above, because a
    [Message_policy.error] rule fails on an informational code.

    A report carrying no messages passes, so pass [~db_dir] to [of_output_dir] for this to
    check anything. Without it the only messages judged are the critical warnings [messages]
    takes from the report text. *)
val assert_no_unexpected_messages : t -> policy:Message_policy.t -> unit

(** The same rule and the same error applied to a list of messages. A stage that produces
    messages without a full report goes through this: [Toolchain.synthesize] returns messages
    and writes no .sta.rpt or .fit.rpt. *)
val assert_messages_allowed : Quartus_message.t list -> policy:Message_policy.t -> unit

(** Raises if the design misses timing, or if the report cannot say that it meets it. Three
    failures, with a message each:

    - the report names no clocks, so nothing was analysed
    - a clock has no setup or hold summary, so that check was never made
    - a slack is negative, naming the clock and the check. The error carries the failing
      paths too where the report has them *)
val assert_meets_timing : t -> unit

(** Raises if [unconstrained_paths] is non-empty, listing them. *)
val assert_fully_constrained : t -> unit

(** Checks the placement Quartus made against the assignments the board asked for: each pin
    present, at the location it named, with the I/O standard it named, and marked as a user
    assignment. Raises naming every pin that differs and how.

    Pass the pins whose ports the top level has, which for a board with no peripherals is
    [Pins.all].

    Raises if no .pin file was read, instead of passing on an empty comparison. *)
val assert_pins_honoured : t -> Pin.t list -> unit

(** Raises if the design used more of anything than [budget] allows. A field of zero in
    [budget] means no limit.

    An absolute budget has to be looked up and rewritten whenever a design moves to another
    part. *)
val assert_fits_within : t -> Capacity.t -> unit

(** Raises if the design used more than [fraction] of any resource the fitter gave a total
    for, naming each with its usage and the part's capacity.

    Raises for a [fraction] outside 0 to 1, and for a report whose summary gave no total at
    all, since that check would otherwise pass without comparing anything. *)
val assert_fits_within_fraction : t -> fraction:float -> unit

(** Raises if a resource the fitter counted out of a total disagrees with the same field of
    [capacity], naming the resource and both numbers.

    The two sources are independent. [Device_intf.S.capacity] is transcribed from the part's
    overview table and used before a compile, and the totals here come from the fitter that
    placed the design. A test putting one against the other settles a new part's numbers.

    Zero on either side means no number and is skipped. Raises when that leaves nothing to
    compare. *)
val assert_capacity_matches : t -> Capacity.t -> unit

(** Resources, timing, area by entity, unconstrained paths and the messages.

    [policy] decides which messages appear and what is printed beside each: an ignored code
    is left out, and an allowed or promoted code carries that rule's reason. Without it,
    every message of warning severity or worse is printed plain. *)
val to_string_hum : ?policy:Message_policy.t -> t -> string
