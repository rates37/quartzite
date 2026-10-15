open! Base

(** Writing a design out as a Quartus project, and the command line every example's main.ml
    uses. *)

module Make (B : Board_intf.S) : sig
  (** The name of the generated top-level module and of its .v file. [Constraints] is given
      the same value for TOP_LEVEL_ENTITY. *)
  val top_name : string

  (** Writes top_name.v, project.qsf, project.sdc and project.qpf into [dir], creating the
      directory if needed. Files the design contributes are written there too, and a file it
      contributed by path is copied in beside them. A manifest of all of them goes in last,
      which is what [Toolchain.clean] reads.

      [hil] (default false) wraps the design in [Hil.Make(B).harness] for
      hardware-in-the-loop tests. In that build the physical switches and keys do
      nothing, as a host will drive them over JTAG.

      A path the design contributed is read now, relative to the working directory of this
      program. An unreadable one raises. Failing here is quick, where the same missing
      file costs the several minutes it can take the Quartus fitter to report the error
       "Error (12006): Node instance instantiates undefined entity".

      Returns what the design contributed, since a caller that goes on to compile needs the
      same values. *)
  val emit
    :  ?hil:bool
    -> Rtl_generator.Make(B).User_application.create_fn
    -> dir:string
    -> project:string
    -> quartus_version:string
    -> Build_inputs.t

  (** The name of every file [emit] wrote relative to its [dir]: the top level, the three
      project files, each file the design generated or had copied in, and the manifest.
      [main] prints this list, so a build rule naming those files as targets can be checked
      against it. *)
  val emitted_files : project:string -> Build_inputs.t -> string list

  (** The command line for a design's main.ml.

      With no arguments it writes the Verilog to stdout, which works with no Quartus
      install. [-emit-project DIR] adds the three project files. [-compile] runs a full
      compile over the result. [-program] compiles and programs the board. [-flash]
      compiles and writes the design to configuration flash, so the board comes up running
      it after a power cycle, using the image [B.Device.configuration_image] names. Also
      [-o FILE], [-project NAME], [-quartus-version V] and [-quartus-root DIR].

      [-hil] builds for hardware-in-the-loop tests (like [emit ~hil:true] does) and adds
      [Hil.message_policy] to the policy. Emit a HIL build into its own directory, as it is
      a different bitstream from the production one.

      [-fit], [-sta], [-assemble] and [-estimate] each run one stage against what an
      earlier [-compile] left in the directory, re-emitting the project first. Several
      together run in stage order. [-sta] is quick as an edited constraint reaches the
      timing analyser in seconds, since the .sdc is the only input the fitter does not
      have to see again. [Toolchain.sta] covers which stage invalidates which, and what a
      stale fit reports.

      [-quartus-root] takes an install [Toolchain.find] does not automatically locate.
      Given it, nowhere else is searched, even if it doesn't contain a Quartus install.

      [quartus_version] defaults to the version of the installed toolchain.

      [message_policy] turns compile messages into build failures. A message at or above
      the policy's severity floor, [Warning] unless the design raises it, whose code no
      rule names, exits non-zero and prints the reason beside every message a rule matched.
      [Message_policy.always_allowed] and the board's own policy are combined in here, with
      the design's rules last so they can override either. State only what this design
      causes. Omitting the argument skips the check. A design with nothing of its own
      passes [Message_policy.empty]. *)
  val main
    :  ?quartus_version:string
    -> ?message_policy:Message_policy.t
    -> Rtl_generator.Make(B).User_application.create_fn
    -> unit

  (** [main] for a design that takes no [Scope.t].

      A [create_fn] takes a scope because [User_application.hierarchical] needs one. A
      hierarchical module is registered in a scope so synthesis keeps it as its own entity
      instead of inlining it, and the area report then accounts for it separately. A design
      that never calls [hierarchical] has no use for the parameter, and writing [_scope] in
      every signature to ignore it is annoying.

      Use this unless the design builds hierarchy or instantiates a PLL. *)
  val main_simple
    :  ?quartus_version:string
    -> ?message_policy:Message_policy.t
    -> (Hardcaml.Signal.t Rtl_generator.Make(B).User_application.I.t
        -> Hardcaml.Signal.t Rtl_generator.Make(B).User_application.O.t)
    -> unit
end
