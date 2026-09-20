(* compile_settings.mli *)
open! Base

(** The compile settings to reach for when a design misses timing or does not fit.

    Each of these is a global assignment, so [Build_inputs.global_assignment] can set any
    of them by name. Going through here instead means the name and the value do not have
    to be looked up and cannot be mistyped. Quartus Prime 18.1 refuses to open a project
    whose .qsf holds either, with "Error (125036): Assignment value ... is illegal" for a
    value and "Error (125048): Error reading Quartus Prime Settings File" for a name, so
    the cost of a typo is a compile that stops at once rather than a compile that runs
    with the wrong settings.

    Try these before a seed sweep. A seed moves the placement of one design without
    changing what the fitter is allowed to do with it, so [Toolchain.sweep_seeds] shows
    the spread a design already has. These change the spread. A design that misses timing
    by more than the seed spread is not going to meet it on another seed.

    A design contributes them the way it contributes anything else, during elaboration:

    {[
      (* 12 MHz short of timing on the pixel clock at the default settings. *)
      Build_inputs.contribute
        (Compile_settings.to_build_inputs
           ~optimisation_mode:Aggressive_performance
           ~register_retiming:true
           ())
    ]}

    Anything not here stays available through [Build_inputs.global_assignment]. The list
    is the settings documented for Quartus Prime Lite 18.1 that a board-level design
    reaches for, not every fitter setting the tool has.

    The [Fitter Settings] table of [DIR/output_files/PROJECT.fit.rpt] lists each of these
    with the value the fitter used and its default, which is where to check that a setting
    reached a compile.

    TODO: a compile has been given [Aggressive_performance], [Standard], and the three
    switches turned on and [AUTO_GLOBAL_CLOCK] turned off. The other five optimisation
    modes, [Auto], and the off value of the three switches have only been accepted by
    [quartus_sh]'s own validation of a [set_global_assignment], which rejects a value
    outside an assignment's legal set. See UNVERIFIED.md. *)

(** What the synthesiser and the fitter optimise for. [Balanced] is the Quartus default:
    timing first, then area, with effort spent where the design is critical.

    The four aggressive and high-effort modes trade compile time for one axis.
    [Aggressive_performance] and [High_performance_effort] both push Fmax, the first by
    accepting more area and power for it. [Aggressive_area] gives up performance for
    logic elements, which is what a design close to filling the part needs.
    [Aggressive_power] and [High_power_effort] do the same for dynamic power. *)
module Optimisation_mode : sig
  type t =
    | Balanced
    | High_performance_effort
    | Aggressive_performance
    | Aggressive_area
    | High_power_effort
    | Aggressive_power
  [@@deriving sexp_of, equal, enumerate]

  (** The OPTIMIZATION_MODE value, quoted where the value has a space in it, as Quartus
      writes it. *)
  val to_qsf_value : t -> string
end

(** How hard the fitter works once the design meets its constraints. [Auto] is the
    Quartus default and stops early on a design that already meets timing, so a compile
    takes less time and the reported slack is the slack the fitter stopped at rather than
    the best it could reach. [Standard] runs the full fitter effort either way, which is
    what to set before reading an Fmax number as the design's headroom. *)
module Fitter_effort : sig
  type t =
    | Auto
    | Standard
  [@@deriving sexp_of, equal, enumerate]

  (** The FITTER_EFFORT value. Both spellings carry the word FIT, e.g. ["STANDARD FIT"],
      and are quoted. ["FAST FIT"] is a third value Quartus takes, left out because it
      trades result quality for compile time, and reachable through
      [Build_inputs.global_assignment]. *)
  val to_qsf_value : t -> string
end

(** {1 One setting at a time} *)

val optimisation_mode : Optimisation_mode.t -> Build_inputs.t
val fitter_effort : Fitter_effort.t -> Build_inputs.t

(** PHYSICAL_SYNTHESIS_REGISTER_RETIMING. Moves registers across combinational logic to
    balance the delay either side of them, which shortens the longest path of a pipeline
    whose stages are uneven. It changes the netlist the timing report is analysing, so a
    design that relies on cycle-accurate behaviour between two registers states that with
    a [PRESERVE_REGISTER] instance assignment. *)
val register_retiming : bool -> Build_inputs.t

(** PHYSICAL_SYNTHESIS_COMBO_LOGIC and PHYSICAL_SYNTHESIS_REGISTER_DUPLICATION, the other
    two physical synthesis options of Quartus Prime Lite 18.1. The first re-synthesises
    combinational logic on critical paths after placement, the second duplicates a
    register whose fanout spans the die. Both cost compile time and logic elements. *)
val physical_synthesis : bool -> Build_inputs.t

(** AUTO_GLOBAL_CLOCK. On by default, which is how a clock arriving on an ordinary pin
    reaches a global clock network at all. Turning it off is for a design that has run out
    of global networks and assigns them itself, with a [GLOBAL_SIGNAL] instance
    assignment per clock. Every clock then routes through ordinary interconnect unless it
    is assigned, and the hold times get worse rather than the design failing. *)
val auto_global_clock : bool -> Build_inputs.t

(** {1 Several at once} *)

(** Every setting given, as one contribution. [seed] is [Build_inputs.seed], here so that
    a design recording the settings it needs records the seed beside them. *)
val to_build_inputs
  :  ?optimisation_mode:Optimisation_mode.t
  -> ?fitter_effort:Fitter_effort.t
  -> ?register_retiming:bool
  -> ?physical_synthesis:bool
  -> ?auto_global_clock:bool
  -> ?seed:int
  -> unit
  -> Build_inputs.t
