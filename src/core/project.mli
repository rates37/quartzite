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

  (** [emit ~hil:true], and the value the harness's identity register holds in this build:
      32 bits of an MD5 of every file [emit] writes, taken with the identity set to 0. The
      same design, board and Quartus version give the same value. Emits the project twice
      to compute it. [Board_hardware.program ~identity] compares it with what a running
      board reads. *)
  val emit_hil
    :  Rtl_generator.Make(B).User_application.create_fn
    -> dir:string
    -> project:string
    -> quartus_version:string
    -> Build_inputs.t * int

  (** The name of every file [emit] wrote relative to its [dir]: the top level, the three
      project files, each file the design generated or had copied in, and the manifest.
      [main] prints this list, so a build rule naming those files as targets can be checked
      against it. *)
  val emitted_files : project:string -> Build_inputs.t -> string list

  (** The command line for a design's main.ml.

      With no arguments it writes the Verilog to stdout, which works with no Quartus
      install. [-emit-project DIR] adds the three project files. [-compile] compiles the
      result, running only the stages Quartus reports stale (see [Build_flow.compile]),
      and [-force] runs every stage. [-program] compiles and programs the board. [-flash]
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
      passes [Message_policy.empty].

      [extra_args] adds the design's own arguments after main's, for a design built from
      parameters given on the command line. [create] runs after parsing, so it can read
      the references the design's specs set:

      {[
        let period_ms = ref 500

        let () =
          main
            ~extra_args:[ "-period", Stdlib.Arg.Set_int period_ms, "MS  Blink period" ]
            ~project:(lazy (Printf.sprintf "blinker_%dms" !period_ms))
            (fun scope i -> Blinker.create ~period_ms:!period_ms scope i)
      ]}

      A key in [extra_args] that is one of main's own (including [-help]), or that appears
      twice, raises before parsing. [-help] lists the design's arguments after main's. An
      anonymous argument raises.

      [project] is the default project name, forced after parsing so it can depend on the
      design's arguments. [-project] overrides it. Without either, the name is the board's.

      [argv] defaults to [Sys.argv]. *)
  val main
    :  ?quartus_version:string
    -> ?message_policy:Message_policy.t
    -> ?extra_args:(Stdlib.Arg.key * Stdlib.Arg.spec * Stdlib.Arg.doc) list
    -> ?project:string Lazy.t
    -> ?argv:string array
    -> Rtl_generator.Make(B).User_application.create_fn
    -> unit

  (** The text [-help] prints for [main] given the same [extra_args] and [project]. Raises
      as [main] does on a clashing key. *)
  val usage
    :  ?extra_args:(Stdlib.Arg.key * Stdlib.Arg.spec * Stdlib.Arg.doc) list
    -> ?project:string Lazy.t
    -> unit
    -> string

  (** [main] for a design that takes no [Scope.t]. The optional arguments are [main]'s.

      A [create_fn] takes a scope for the calls that need one:
      [User_application.hierarchical], which registers a module in the scope so synthesis
      keeps it as its own entity, and each part that instantiates a vendor primitive or
      module, such as [Pll.create] and [Memory], which build a simulation model in place of
      the primitive when the scope is flattened. A design that calls
      none of them has no use for the parameter.

      Use this unless the design calls something that takes a [Scope.t]. *)
  val main_simple
    :  ?quartus_version:string
    -> ?message_policy:Message_policy.t
    -> ?extra_args:(Stdlib.Arg.key * Stdlib.Arg.spec * Stdlib.Arg.doc) list
    -> ?project:string Lazy.t
    -> ?argv:string array
    -> (Hardcaml.Signal.t Rtl_generator.Make(B).User_application.I.t
        -> Hardcaml.Signal.t Rtl_generator.Make(B).User_application.O.t)
    -> unit
end
