(* report.mli *)
open! Core

(** Reads what Quartus wrote about a compile, so a build can be checked.

    Quartus reports everything in the same ASCII table format, so there's one table parser
    here and the rest is looking up rows in it. *)

type t

(** One row of the fitter summary: what the design used, and what the part has. The fitter
    writes most rows as "113 / 49,760 ( < 1 % )", and a few, "Total registers" among them,
    as a bare count. [available] is [None] for those. *)
type usage =
  { used : int
  ; available : int option
  }
[@@deriving sexp, equal]

(** Normalised, because families don't agree on names. Cyclone IV counts logic elements
    and Cyclone V counts ALMs; whatever the report calls it ends up in
    [logic_elements]. *)
type resources =
  { logic_elements : usage
  ; registers : usage
  ; memory_bits : usage
  ; multipliers : usage
  ; pins : usage
  ; plls : usage
  }
[@@deriving sexp, equal]

(** What the analyser said about a clock. Every figure is an option. [None] means
    the report carried no such summary. A missing slack indicates the timing of the
    design was never analysed, and [assert_meets_timing] will treat it as a failure. *)
type timing =
  { clock : string
  ; fmax_mhz : float option
  ; restricted_fmax_mhz : float option
    (** Fmax with device limits applied. This is the honest number: plain [fmax_mhz] can
          claim a speed the part isn't rated for. *)
  ; setup_slack_ns : float option
    (** The worst across every corner in the report, not just the slow one. *)
  ; hold_slack_ns : float option
    (** Likewise. Hold violations usually show up at the fast corner, so checking the
          slow model alone would miss them. *)
  }
[@@deriving sexp, equal]

(** One timing path, as the .sta.rpt reports: a register or port at each end, and the
    slack at one corner. The node names are the ones in the post-fit netlist, so an
    unnamed Hardcaml signal will show as something like [_74[6]]. *)
type path =
  { clock : string
  ; corner : string (** e.g. "Slow 1200mV 85C". A path is reported once per corner. *)
  ; kind : [ `Setup | `Hold ]
  ; from_ : string
  ; to_ : string
  ; slack_ns : float
  }
[@@deriving sexp_of, equal]

(** What one module in the hierarchy cost from the synthesis report. The numbers include
    everything below the entity, so the top level's figures are the whole design's. *)
type entity_usage =
  { entity : string (** The full hierarchy name, "|de10_lite_top|blinker:blinker". *)
  ; logic_elements : int
  ; registers : int
  ; memory_bits : int
  }
[@@deriving sexp_of, equal]

(** One line of the .pin file, which is Quartus' record of what every pin of the package
    ended up as. Unused, reserved and dedicated pins are in there too. [user_assigned]
    separates these. *)
type pin_assignment =
  { name : string (** "ledr[0]", or "RESERVED_INPUT" for a pin the design does not use. *)
  ; location : string (** "A8". The .pin file writes no "PIN_" prefix, unlike the .qsf. *)
  ; direction : string (** "input", "output", "bidir", "power", "gnd", or empty. *)
  ; io_standard : Io_standard.t option (** Absent for a pin carrying no signal. *)
  ; io_bank : string option
    (** A bank is not always a number: MAX 10 has banks 1A and 1B. *)
  ; user_assigned : bool (** The file's "User Assignment" column. *)
  }
[@@deriving sexp_of, equal]

(** Reads the .sta.rpt and .fit.rpt out of a Quartus output_files directory.

    The .map.rpt and the .pin file are read from the same directory when they are there.
    They are what [usage_by_entity] and [pin_assignments] come from, and both are empty
    when the directory has only what the timing analyser and the fitter wrote.

    [project] selects which reports to read: exactly [<project>.sta.rpt] and
    [<project>.fit.rpt], with an error naming the file if it is absent.

    Structured messages are written to the project's [db/] directory rather than in
    [output_files/], so they are only read when [db_dir] says where that is. Without it
    [messages] falls back to the report text, which carries less. [project] also picks out
    one project's .qmsg files there. *)
val of_output_dir : ?db_dir:string -> ?project:string -> string -> t Or_error.t

(** [of_output_dir] for a directory the fitter may not have written to. The .sta.rpt is
    required and everything else, the .fit.rpt included, is read only when it is there.

    This is what [Toolchain.sta] reads back. quartus_sta run on its own rewrites the
    .sta.rpt and touches no other report, and an early timing estimate writes no fitter
    report at all.

    With no .fit.rpt the resource figures are all absent, so [assert_fits_within],
    [assert_fits_within_fraction] and [assert_capacity_matches] have nothing to compare
    and raise. Use [of_output_dir] where a compile has run and the resource numbers are
    the point. *)
val timing_of_output_dir : ?db_dir:string -> ?project:string -> string -> t Or_error.t

(** For testing a parser change against a report you already have. [fitter] left out gives
    the same empty resource figures [timing_of_output_dir] gives for a directory with no
    .fit.rpt in it. *)
val of_strings
  :  ?map:string
  -> ?pin:string
  -> ?fitter:string
  -> timing:string
  -> unit
  -> t Or_error.t

val resources : t -> resources

(** The six resources of a fitter summary with the name each is printed under, in the
    order [to_string_hum] prints them. Exposed so that a module walking the same list,
    [Baseline] among them, does not keep a second copy of it. *)
val resource_fields : (string * (resources -> usage)) list

(** One entry per clock. Empty if the design has no clocked logic. *)
val timing : t -> timing list

(** The [count] tightest paths in the report, worst first, across every clock, corner and
    kind. Defaults to five, because the full list on a real design runs to thousands and
    the first few are the ones anyone acts on.

    Empty unless the .sta.rpt carried the per-path panels. Quartus writes those only when
    TIMEQUEST_REPORT_WORST_CASE_TIMING_PATHS is on, which [Constraints.qsf] sets. *)
val worst_paths : ?count:int -> t -> path list

(** Logic and registers per module from the .map.rpt. One entry per node of the
    compilation hierarchy in report order, so the top level comes first.

    A design synthesised as a single module has one entry. Wrap a design in
    [User_application.hierarchical] to see its parts separately. *)
val usage_by_entity : t -> entity_usage list

(** Every pin of the package as per .pin file, including the unused and reserved ones
    in file order. *)
val pin_assignments : t -> pin_assignment list

(** The same parse applied to a .pin file on its own, for a caller that has one and no
    reports to go with it. Returns the empty list for text with no pin-out table in it. *)
val pin_assignments_of_string : string -> pin_assignment list

(** Anything the timing analyser did not check, as "property (setup n, hold n)".

    Worth looking at even when timing passes. An unconstrained path isn't analysed at all,
    so a design can report timing closure while most of it was never examined. *)
val unconstrained_paths : t -> string list

(** Everything Quartus recorded about the compile, in file-name then file order, from the
    .qmsg files [of_output_dir] was told to read.

    A report with no .qmsg behind it falls back to the lines beginning "Critical Warning"
    in the .rpt text, so a report built by [of_strings] still answers the question. The
    fallback carries the severity, the code out of the "Critical Warning (169026):"
    prefix, and the text. It carries no tool and no symbolic name, and it finds critical
    warnings only, not the plain warnings the structured messages include. A line written
    without a code in it gets code 0.

    The two sources are never mixed. Where the .qmsg files were read they are the whole
    answer, since they already contain every line the scrape would find. *)
val messages : t -> Quartus_message.t list

(** [messages] filtered to a severity and above, ordered as [messages] is.

    [messages_at_least t Critical_warning] is the one question to ask about what the
    toolchain complained about, and it answers from whichever source the report has. *)
val messages_at_least : t -> Quartus_message.severity -> Quartus_message.t list

(** Raises if any message in the compile fails [policy], naming the offenders, the reason
    of any rule that promoted one, and their codes, so each can be looked up and the
    policy updated in the same change.

    This is -Werror with an exception list, and the exception list belongs to the project
    being built. Nothing is added here: [policy] is the whole of it. A code that is benign
    for one design may be a real problem for another, and a default applied here would hide
    it everywhere. [Project.main] combines [Message_policy.always_allowed], the board's
    policy and the design's, and passes the result through.

    Every message is judged, not [messages_at_least t Warning], because a
    [Message_policy.error] rule fails on an informational code.

    A report carrying no messages passes, so pass [~db_dir] to [of_output_dir] for this to
    check anything. Without it the only thing checked is the critical warnings [messages]
    scrapes out of the report text. *)
val assert_no_unexpected_messages : t -> policy:Message_policy.t -> unit

(** The same rule, and the same message, applied to a list of messages directly. A stage
    that produces messages without a full report goes through this:
    [Toolchain.synthesize] returns messages and writes no .sta.rpt or .fit.rpt. *)
val assert_messages_allowed : Quartus_message.t list -> policy:Message_policy.t -> unit

(** Raises if the design does not meet timing, or if the report is in no position to say
    that it does. Three separate failures, with a message each:

    - the report names no clocks at all, so nothing was analysed
    - a clock has no setup or hold summary, so that check was never made
    - a slack is negative, naming the clock and which check. The error carries the failing
      paths as well when the report has them *)
val assert_meets_timing : t -> unit

(** Raises if [unconstrained_paths] is non-empty, listing them.

    Deliberately separate from [assert_meets_timing]. *)
val assert_fully_constrained : t -> unit

(** Checks the placement Quartus actually made against the assignments a board asked for:
    each pin present, at the location it named, with the I/O standard it named, and marked
    as a user assignment. Raises naming every pin that differs and how.

    Pass the pins whose ports the top level actually has, which for a board with no
    peripherals is [Pins.all]. A pin's [location] may be written either way round,
    "PIN_A8" or "A8".

    Raises if no .pin file was read, rather than passing on an empty comparison. *)
val assert_pins_honoured : t -> Pin.t list -> unit

(** Raises if the design used more of anything than [budget] allows. A field of zero in
    [budget] means "don't care" rather than "must be zero".

    An absolute budget has to be looked up and rewritten whenever a design moves to
    another part. [assert_fits_within_fraction] asks the same question without one. *)
val assert_fits_within : t -> Capacity.t -> unit

(** Raises if the design used more than [fraction] of any resource the fitter gave a total
    for, naming each one with its usage and the part's capacity.

    The limit comes out of the report itself, so this says "leave a tenth of the part
    free" without naming the part. Resources the fitter reported as a bare count are not
    checked, which on MAX 10 and Cyclone IV means registers.

    Raises for a [fraction] outside 0 to 1, and for a report whose summary gave no total
    at all, since that check would otherwise pass without comparing anything. *)
val assert_fits_within_fraction : t -> fraction:float -> unit

(** Raises if a resource the fitter counted out of a total disagrees with the same field
    of [capacity], naming the resource and both numbers.

    The two sources are independent: [Device_intf.S.capacity] is transcribed from the
    part's overview table and used before a compile, and the denominators here come from
    the fitter that placed the design. A test putting one against the other is what
    settles a new part's numbers.

    Zero on either side is "no number" and is skipped. Raises when that leaves nothing to
    compare. *)
val assert_capacity_matches : t -> Capacity.t -> unit

(** Resources, timing, area by entity, unconstrained paths and the messages, in that
    order.

    [policy] decides which messages appear and what is printed beside each: a code it
    ignores is left out, and a code it allows or promotes carries that rule's reason.
    Without it every message of warning severity or worse is printed plain. *)
val to_string_hum : ?policy:Message_policy.t -> t -> string
