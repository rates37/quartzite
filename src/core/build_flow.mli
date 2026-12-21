open! Core

(** The compile, check and program sequence.

    Each step prints what it did and exits non-zero with the reason if it fails, so a
    front end has no error handling responsibility, and behaviour is uniform across 
    front ends that use these functions.

    Nothing here is board-specific. Flashing takes the two values that differ per board
    ([Device_intf.S.configuration_image] and the device's ordering code) as arguments.

    [policy] of [None] skips the message check. *)

(** Prints [error] to stderr and exits 1. *)
val die : Error.t -> _

(** [die] on an [Error], the value on an [Ok]. *)
val ok_or_die : 'a Or_error.t -> 'a

(** Finds Quartus or exits saying where it looked. [hint] is a directory to use instead of
    searching default install locations. *)
val find_toolchain : ?hint:string -> unit -> Toolchain.t

(** The bitstream a compile of PROJECT in [dir] writes: [dir]/output_files/PROJECT.sof. Both
    front ends hand this to [program] and [flash]. *)
val sof : dir:string -> project:string -> string

(** Runs [f], exiting with what it raised instead of raising. The assertions in [Report] and
    [Baseline] raise so a test can catch them. *)
val or_die_on_raise : (unit -> unit) -> unit

(** Applies [Report.assert_no_unexpected_messages] exiting with what it says instead of
    raising. *)
val assert_allowed : Report.t -> policy:Message_policy.t option -> unit

(** Compiles, prints the report with each message the policy matched carrying its reason,
    and puts it through [assert_allowed]. Returns the report.

    Runs only the stages whose inputs changed since they last ran in [dir], as
    [Toolchain.first_stale] reports them. When it skips a stage it prints a line saying
    which was skipped and why. With nothing to run, it reads and checks the report the
    last compile left, so a changed [policy] still applies. If Quartus cannot say, it
    runs every stage. [force] (default false) runs every stage without checking. *)
val compile
  :  ?force:bool
  -> Toolchain.t
  -> dir:string
  -> project:string
  -> policy:Message_policy.t option
  -> Report.t

(** Runs analysis and synthesis alone, prints the messages [policy] has something to say
    about, and applies [policy]. Returns every message, including the INFO ones that were
    not printed. *)
val synthesize
  :  Toolchain.t
  -> dir:string
  -> project:string
  -> policy:Message_policy.t option
  -> Quartus_message.t list

(** Runs the fitter alone and reports as [synthesize] does. Needs a netlist, so the RTL must
    not have changed since [synthesize] or [compile] last ran. See [Toolchain.fit]. *)
val fit
  :  Toolchain.t
  -> dir:string
  -> project:string
  -> policy:Message_policy.t option
  -> Quartus_message.t list

(** Runs the timing analyser alone against the fit already in [dir], prints the report, and
    puts it through [assert_allowed].

    This is the fast path for a .sdc change: re-emit the project and run this.
    Against a fit made from different RTL, the report will describe the netlist that was
    placed. *)
val sta
  :  Toolchain.t
  -> dir:string
  -> project:string
  -> policy:Message_policy.t option
  -> Report.t

(** Runs the assembler alone, writing the .sof from the fit already in [dir], and reports as
    [synthesize] does. *)
val assemble
  :  Toolchain.t
  -> dir:string
  -> project:string
  -> policy:Message_policy.t option
  -> Quartus_message.t list

(** Runs the early timing estimate, prints the report, and puts it through [assert_allowed].
    An estimated Fmax with no fit and no bitstream. *)
val early_timing_estimate
  :  Toolchain.t
  -> dir:string
  -> project:string
  -> policy:Message_policy.t option
  -> Report.t

(** Configures the FPGA with [sof]. [jtag_idcode] is the board's [Device_intf.S.jtag_idcode],
    which finds the board on the chain without a position. [cable] and [device_index]
    override it. See [Toolchain.program]. *)
val program
  :  Toolchain.t
  -> sof:string
  -> ?cable:string
  -> ?device_index:int
  -> ?jtag_idcode:int
  -> unit
  -> unit

(** Converts [sof] into the image [configuration_image] names, writes it into flash, and
    prints the image's path. [device] is the FPGA's ordering code, which a .jic needs to
    name the serial flash loader. The device on the chain is selected similarly as in
    [program]. *)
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
