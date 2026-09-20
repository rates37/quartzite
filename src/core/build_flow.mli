(* build_flow.mli *)
open! Core

(** The compile-check-program sequence, shared by the two front ends that offer it: the
    [quartzite] command line, and the [main] every example executable gets from
    [Project.Make].

    Both parse their own flags, one with [Core.Command] and one with [Stdlib.Arg], and
    then call the functions here. Each step prints what it did and exits non-zero with the
    reason if it failed, so a front end has no error handling of its own to get wrong.

    Nothing here is board-specific. Flashing takes the two values that differ per board,
    [Device_intf.S.configuration_image] and the device's ordering code, as arguments. *)

(** Prints [error] to stderr and exits 1. *)
val die : Error.t -> _

(** [die] on an [Error], the value on an [Ok]. *)
val ok_or_die : 'a Or_error.t -> 'a

(** Finds Quartus, or exits saying where it looked. [hint] is a directory to use instead
    of searching. *)
val find_toolchain : ?hint:string -> unit -> Toolchain.t

(** The bitstream a compile of [project] in [dir] writes: [dir]/output_files/[project].sof.
    Both front ends hand this to [program] and [flash]. *)
val sof : dir:string -> project:string -> string

(** Runs [f], exiting with what it raised rather than raising the exception. The
    assertions in [Report] and [Baseline] raise so that a test can catch them, and a front
    end applying one wants an exit code and a message instead. *)
val or_die_on_raise : (unit -> unit) -> unit

(** Applies [Report.assert_no_unexpected_messages], exiting with what it says rather than
    raising. [policy] of [None] skips the check, which is what a front end passes when its
    policy flag was not given. *)
val assert_allowed : Report.t -> policy:Message_policy.t option -> unit

(** Runs a full compile, prints the report with each message the policy matched carrying
    its reason, and puts it through [assert_allowed].

    Returns the report so a caller can ask it anything else. *)
val compile
  :  Toolchain.t
  -> dir:string
  -> project:string
  -> policy:Message_policy.t option
  -> Report.t

(** Runs analysis and synthesis alone, prints the messages [policy] has something to say
    about, and applies [policy] as [compile] does. Returns all the messages, including the
    informational ones that were not printed. *)
val synthesize
  :  Toolchain.t
  -> dir:string
  -> project:string
  -> policy:Message_policy.t option
  -> Quartus_message.t list

(** Runs the fitter alone and reports as [synthesize] does. Needs a netlist, so the RTL
    must not have changed since [synthesize] or [compile] last ran. See {!Toolchain.fit}
    for which stage invalidates which. *)
val fit
  :  Toolchain.t
  -> dir:string
  -> project:string
  -> policy:Message_policy.t option
  -> Quartus_message.t list

(** Runs the timing analyser alone against the fit already in [dir], prints the report,
    and puts it through [assert_allowed].

    The fast path for a .sdc change: re-emit the project and run this, in seconds. Against
    a fit made from different RTL the report describes the netlist that was placed, and
    nothing says so. *)
val sta
  :  Toolchain.t
  -> dir:string
  -> project:string
  -> policy:Message_policy.t option
  -> Report.t

(** Runs the assembler alone, writing the .sof from the fit already in [dir], and reports
    as [synthesize] does. *)
val assemble
  :  Toolchain.t
  -> dir:string
  -> project:string
  -> policy:Message_policy.t option
  -> Quartus_message.t list

(** Runs the early timing estimate flow, prints the report, and puts it through
    [assert_allowed]. An estimated Fmax with no fit and no bitstream. *)
val early_timing_estimate
  :  Toolchain.t
  -> dir:string
  -> project:string
  -> policy:Message_policy.t option
  -> Report.t

(** Configures the FPGA with [sof] over JTAG and prints the file programmed.
    [jtag_idcode] is the board's [Device_intf.S.jtag_idcode], which finds the board on the
    chain without a position; [cable] and [device_index] override it. See
    {!Toolchain.program}. *)
val program
  :  Toolchain.t
  -> sof:string
  -> ?cable:string
  -> ?device_index:int
  -> ?jtag_idcode:int
  -> unit
  -> unit

(** Converts [sof] into the configuration image [configuration_image] names, writes it
    into flash, and prints the image's path. [device] is the FPGA's ordering code, which
    a .jic needs to name the serial flash loader. The device on the chain is selected as
    it is for [program]. *)
val flash
  :  Toolchain.t
  -> sof:string
  -> configuration_image:[ `Pof | `Jic of string ]
  -> device:string
  -> ?cable:string
  -> ?device_index:int
  -> ?jtag_idcode:int
  -> unit
  -> unit
