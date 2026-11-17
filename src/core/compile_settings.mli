open! Base

(** The compile settings to reach for when a design misses timing or doesn't fit.

    Each of these is a global assignment, so [Build_inputs.global_assignment] can set any of
    them by name. Going through this module means the name and the value cannot be
    mistyped. Quartus Prime 18.1 refuses to open a project whose .qsf has either wrong,
    with "Error (125036): Assignment value ... is illegal" for a value and
    "Error (125048): Error reading Quartus Prime Settings File" for a name.

    Try these before a seed sweep. A seed moves the placement of one design without changing
    what the fitter can do with it, so [Toolchain.sweep_seeds] shows the spread a design
    already has. These settings change that spread. A design missing timing by more than the
    seed spread will not meet it on another seed.

    A design contributes them during elaboration, like anything else:

    {[
      (* 12 MHz short of timing on the pixel clock at the default settings. *)
      Build_inputs.contribute
        (Compile_settings.to_build_inputs
           ~optimisation_mode:Aggressive_performance
           ~register_retiming:true
           ())
    ]}

    The list is the settings a board-level design reaches for, not every fitter setting
    Quartus has. Anything else is available through [Build_inputs.global_assignment].

    The Fitter Settings table of DIR/output_files/PROJECT.fit.rpt gives each setting with
    the value the fitter used and its default, which is where to check that a setting
    reached a compile. Every non-default optimisation mode also logs Info (16303) naming
    itself, e.g., "High Power Effort optimization mode selected". [High_power_effort]
    doesn't change any row in the table, so that message is the only confirmation that it
    was applied.

    Every value here has been through a Quartus compile to check. Switching the three
    physical-synthesis switches off overrides [Aggressive_performance], which turns two of
    them on. *)

(** What the synthesiser and the fitter optimise for. [Balanced] is the Quartus default:
    timing first, then area, with effort spent where the design is critical.

    The other five trade compile time for one axis. [Aggressive_performance] and
    [High_performance_effort] both push Fmax, the first accepting more area and power for
    it. [Aggressive_area] gives up performance for logic elements, which suits a design
    close to filling the part. [Aggressive_power] and [High_power_effort] do the same for
    dynamic power. *)
module Optimisation_mode : sig
  type t =
    | Balanced
    | High_performance_effort
    | Aggressive_performance
    | Aggressive_area
    | High_power_effort
    | Aggressive_power
  [@@deriving sexp_of, equal, enumerate]

  (** The OPTIMIZATION_MODE value, quoted where it has a space. *)
  val to_qsf_value : t -> string
end

(** How hard the fitter works once the design meets its constraints. [Auto] is the Quartus
    default and stops early on a design that already meets timing, so the compile is
    shorter and the reported slack is where the fitter stopped rather than the best it
    could reach. [Standard] runs the full effort either way. *)
module Fitter_effort : sig
  type t =
    | Auto
    | Standard
  [@@deriving sexp_of, equal, enumerate]

  (** The FITTER_EFFORT value. Both spellings carry the word FIT, e.g., ["STANDARD FIT"],
      and are quoted. Quartus can take, ["FAST FIT"], but left out because it trades
      result quality for compile time. It is still reachable through
      [Build_inputs.global_assignment]. *)
  val to_qsf_value : t -> string
end

(** {1 One setting at a time} *)

val optimisation_mode : Optimisation_mode.t -> Build_inputs.t
val fitter_effort : Fitter_effort.t -> Build_inputs.t

(** PHYSICAL_SYNTHESIS_REGISTER_RETIMING. Moves registers across combinational logic to
    balance the delay either side, which shortens the longest path of a pipeline with
    uneven stages. It changes the netlist the timing report describes, so a design that
    depends on cycle-accurate behaviour between two registers states that with a
    PRESERVE_REGISTER instance assignment. *)
val register_retiming : bool -> Build_inputs.t

(** PHYSICAL_SYNTHESIS_COMBO_LOGIC and PHYSICAL_SYNTHESIS_REGISTER_DUPLICATION, the other
    two physical synthesis options in Quartus Prime Lite 18.1. The first re-synthesises
    combinational logic on critical paths after placement. The second duplicates a register
    whose fanout spans the die. Both cost compile time and logic elements. *)
val physical_synthesis : bool -> Build_inputs.t

(** AUTO_GLOBAL_CLOCK. On by default, which is how a clock on an ordinary pin reaches a
    global clock network. Turn it off for a design that has run out of global networks and
    assigns them itself with a GLOBAL_SIGNAL instance assignment per clock. Every unassigned
    clock then routes through ordinary interconnect, which makes hold times worse instead of
    failing the design. *)
val auto_global_clock : bool -> Build_inputs.t

(** {1 Several at once} *)

(** Every setting given. An omitted setting adds no assignment and leaves the Quartus
    default. [seed] is [Build_inputs.seed], here so a design records the seed beside
    the settings it needs. *)
val to_build_inputs
  :  ?optimisation_mode:Optimisation_mode.t
  -> ?fitter_effort:Fitter_effort.t
  -> ?register_retiming:bool
  -> ?physical_synthesis:bool
  -> ?auto_global_clock:bool
  -> ?seed:int
  -> unit
  -> Build_inputs.t
