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

(** Applies [Report.assert_no_unexpected_messages], exiting with what it says rather than
    raising. [allowed] of [None] skips the check, which is what a front end passes when
    its allowlist flag was not given. *)
val assert_allowed : Report.t -> allowed:int list option -> unit

(** Runs a full compile, prints the report, and puts it through [assert_allowed].

    Returns the report so a caller can ask it anything else. *)
val compile
  :  Toolchain.t
  -> dir:string
  -> project:string
  -> allowed:int list option
  -> Report.t

(** Runs analysis and synthesis alone, prints every message of warning severity or worse,
    and applies [allowed] as [compile] does. Returns all the messages, including the
    informational ones that were not printed. *)
val synthesize
  :  Toolchain.t
  -> dir:string
  -> project:string
  -> allowed:int list option
  -> Quartus_message.t list

(** Configures the FPGA with [sof] over JTAG and prints the file programmed. *)
val program
  :  Toolchain.t
  -> sof:string
  -> ?cable:string
  -> ?device_index:int
  -> unit
  -> unit

(** Converts [sof] into the configuration image [configuration_image] names, writes it
    into flash, and prints the image's path. [device] is the FPGA's ordering code, which
    a .jic needs to name the serial flash loader. *)
val flash
  :  Toolchain.t
  -> sof:string
  -> configuration_image:[ `Pof | `Jic of string ]
  -> device:string
  -> ?cable:string
  -> ?device_index:int
  -> unit
  -> unit
