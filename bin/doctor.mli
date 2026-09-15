(* doctor.mli *)
open! Core

(** What [quartzite doctor] prints: the host, the Quartus install and its version, whether
    that install can build in a directory, the Nios II tools, and each cable on the JTAG
    chain with the device on it and the boards carrying that device. The output is meant
    to be pasted whole into a bug report. *)

(** "WSL 2 (Ubuntu), kernel ...", "WSL 1, kernel ..." or "Linux, kernel ...", from the
    contents of /proc/sys/kernel/osrelease and $WSL_DISTRO_NAME. Exposed so it can be tested
    without being run on each kind of host. *)
val describe_host : osrelease:string option -> wsl_distro:string option -> string

(** Prints the report for building in [dir], and returns [false] if anything a compile or
    programming needs is missing: no Quartus install, a directory the install cannot build
    in, or a jtagconfig that fails. No cable attached is reported and is not a failure. *)
val run : Board_entry.t list -> ?quartus_root:string -> dir:string -> unit -> bool
