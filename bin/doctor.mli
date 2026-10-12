open! Core

(** The output of [quartzite doctor]: the host, the Quartus install and its version, whether
    that install can build in a directory, the Nios II tools, and each cable on the JTAG
    chain with its device and the boards carrying that device. Paste it whole into a bug
    report. *)

(** Describes the host as "WSL 2 (Ubuntu), kernel ...", "WSL 1, kernel ..." or "Linux,
    kernel ...", from /proc/sys/kernel/osrelease and $WSL_DISTRO_NAME. Exposed so a test
    can cover each kind of host. *)
val describe_host : osrelease:string option -> wsl_distro:string option -> string

(** Prints the report for building in [dir]. Returns [false] if a compile or programming
    would fail: no Quartus install, a directory the install cannot build in, or a failing
    jtagconfig. No cable attached is reported and is not a failure. *)
val run : Board_entry.t list -> ?quartus_root:string -> dir:string -> unit -> bool
