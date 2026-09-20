(* project.mli *)
open! Base

(** Writes out everything Quartus needs for a design: the Verilog top level and the three
    project files, all from one executable.

    This is a functor rather than a function taking [(module Board_intf.S)]. The design
    function's type mentions the board's [I] and [O], so there's no way to write it down
    without the board in scope; with the board packed into a first-class module,
    [create_fn] would have nothing to refer to. *)

module Make (B : Board_intf.S) : sig
  (** The name of the generated top-level module, and of the .v file it goes in.
      [Constraints] gets given the same value for TOP_LEVEL_ENTITY, so the two can't end
      up different. *)
  val top_name : string

  (** Writes four files into [dir], creating it if it doesn't exist: top_name.v, plus
      project.qsf, project.sdc and project.qpf. A design contributing files of its own,
      a .mif or a wrapper, gets those written there too, and a file it contributed by its
      path on disk is copied in beside them.

      A copy whose source cannot be read raises, naming the path and the working directory
      the relative path was resolved against. That is a missing file rather than a Quartus
      failure, and finding out here costs seconds instead of the several minutes it takes
      the fitter to reach "Error (12006): Node instance instantiates undefined entity".

      A {!Manifest} listing all of them, with a digest of each, goes in beside them, so
      [Toolchain.clean] can delete what was generated here and leave anything else alone.

      Returns what the design contributed so a caller knows which files exist. *)
  val emit
    :  Rtl_generator.Make(B).User_application.create_fn
    -> dir:string
    -> project:string
    -> quartus_version:string
    -> Build_inputs.t

  (** The names, relative to the project directory, of every file [emit] put there for
      [project]: the top level, the three project files, each file the design generated,
      each file it had copied in, and the manifest. [main] prints this list after emitting,
      so a build rule naming the files as targets can be checked against it. *)
  val emitted_files : project:string -> Build_inputs.t -> string list

  (** Standard [main] for an example design.

      With no arguments it writes Verilog to stdout, which has to work on a machine with
      no Quartus installed. [-emit-project DIR] adds the three project files. [-compile]
      runs Quartus over the result. [-program] compiles and then programs the board.
      [-flash] compiles and writes the design into configuration flash instead, so the
      board comes up running it after a power cycle. Which image that takes comes from
      [B.Device.configuration_image]. Also accepts [-o FILE], [-project NAME],
      [-quartus-version V] and [-quartus-root DIR].

      [-fit], [-sta], [-assemble] and [-estimate] run one stage against whatever an
      earlier [-compile] left in the directory, each re-emitting the project first.
      [-sta] is the one to reach for: an edited constraint reaches the timing analyser in
      seconds, since the .sdc is the only input the fitter does not have to see again.
      {!Toolchain.sta} says which stage invalidates which, and what a stale fit reports.
      Several given at once run in stage order.

      [-quartus-root] is the escape hatch for an install somewhere [Toolchain.find]
      doesn't look. Given it, nowhere else is searched.

      [quartus_version] defaults to whatever toolchain is actually installed rather than
      to a hardcoded string, since declaring a version you haven't got causes its own
      problems.

      [message_policy] turns a compile's warnings into build failures: any message at or
      above the policy's severity floor, [Warning] unless the design moves it, whose code
      no rule names exits non-zero, naming what failed and printing the reason beside
      every message a rule matched. State only what this design causes.
      [Message_policy.always_allowed] and the board's
      [Board_intf.Without_pins.message_policy] are combined in here, with the design's
      rules last so it can override either. Omitting the argument skips the check, so a
      design with nothing of its own to say passes [Message_policy.empty]. *)
  val main
    :  ?quartus_version:string
    -> ?message_policy:Message_policy.t
    -> Rtl_generator.Make(B).User_application.create_fn
    -> unit

  (** [main] for a design that takes no [Scope.t].

      A [create_fn] takes a scope because [User_application.hierarchical] needs one: a
      hierarchical module is registered in a scope so it comes out of synthesis as its own
      entity rather than inlined, and the area report can then account for it separately.
      A design that never calls [hierarchical] has no use for the parameter, and writing
      [_scope] in every signature to ignore it is noise.

      Use this one unless you build hierarchy; the scope is still there under [main]. *)
  val main_simple
    :  ?quartus_version:string
    -> ?message_policy:Message_policy.t
    -> (Hardcaml.Signal.t Rtl_generator.Make(B).User_application.I.t
        -> Hardcaml.Signal.t Rtl_generator.Make(B).User_application.O.t)
    -> unit
end
