(* toolchain.mli *)
open! Core

(** Finding a Quartus install and running its command-line tools, so no project has to
    hardcode a path or a version.

    Nothing here knows anything about what's being compiled.

    {2 WSL}

    Running a Windows Quartus install from WSL works and needs no wrapper. The .exe tools
    run directly, and jtagconfig and quartus_pgm reach a USB-Blaster through the Windows
    JTAG server, so there's no need for usbipd or a Linux driver.

    That does shape the API though. WSL doesn't translate command-line arguments, so a
    Windows executable given /mnt/c/foo/bar.sof can't open it. Every function below runs
    its tool with the working directory set to the file's directory and passes just the
    filename. Nothing here can help with paths outside the Windows-visible filesystem;
    from WSL those won't work at all. *)

type t

module Cable : sig
  type t =
    { index : int (** How jtagconfig numbers them, starting at 1. *)
    ; name : string (** e.g. "USB-Blaster [USB-0]". *)
    ; device : string option
      (** The first device on the chain, e.g. "10M50DA(.|ES)/10M50DC". [None] means the
              cable is there but we couldn't read the chain. *)
    }
  [@@deriving sexp_of, equal]

  (** Parses jtagconfig output, exposed so it can be tested: the interesting cases (a
      broken chain, more than one cable) are hard to arrange on demand and you shouldn't
      need a board plugged in to check the parsing. *)
  val parse : string -> t list
end

(** Finds a Quartus install.

    If [hint] is given (that's what -quartus-root sets) it is used and nothing else is
    looked at. Same for $QUARTUS_ROOTDIR. Either may name the install directory or the
    quartus directory inside it, and either gives an error if there's no Quartus there
    rather than falling back to a search: once you've been told where it is, guessing
    somewhere else is worse than failing.

    Otherwise it checks PATH, then these directories, and takes the highest version:

    {v
      /opt/{intelFPGA_lite,intelFPGA,altera}/<version>/quartus
      $HOME/{intelFPGA_lite,intelFPGA,altera}/<version>/quartus
      /mnt/c/{intelFPGA_lite,intelFPGA,altera}/<version>/quartus     (WSL)
      /mnt/d/{intelFPGA_lite,intelFPGA,altera}/<version>/quartus     (WSL)
    v}

    That list is deliberately short and hardcoded. Only the vendor directories themselves
    are read. If your install is somewhere else, say so with QUARTUS_ROOTDIR or -quartus-root.

    A candidate only counts if quartus_sh is actually under it. A directory named like an
    install doesn't mean there is one: on a machine with both, /mnt/c/intelFPGA/18.1 can
    hold nothing but ModelSim while the real toolchain is in /mnt/c/intelFPGA_lite/18.1. *)
val find : ?hint:string -> unit -> t Or_error.t

(** The quartus directory itself, which is what $QUARTUS_ROOTDIR usually points at. *)
val root : t -> string

(** e.g. "18.1.0". Read out of <root>/version.txt, so we don't have to run anything to
    find it out. *)
val version : t -> string

(** Finds a tool by base name, adding .exe if the install needs it.

    The Nios II tools are split across two directories: some (nios2-terminal) sit in
    <root>/bin64 with everything else, and others (elf2flash, bin2flash) are only in
    <root>/../nios2eds/bin. Both get searched.

    Raises if the tool isn't there, listing the directories it looked in. A tool that
    won't resolve means a broken install, and failing here is easier to understand than an
    exec error further down. *)
val bin : t -> string -> string

(** Runs a full compile of [project] in [dir], and reads back what Quartus said about it.

    Quartus tends to print the actual reason for a failure a couple of hundred lines above
    its summary. A failed compile's error therefore carries the critical warnings and
    errors from the structured [db/*.qmsg] files, falling back to a scan of the output for
    lines starting with "Error" or "Critical Warning" when a stage died before writing
    any.

    A compile that finishes still isn't necessarily a compile that worked. The returned
    [Report.t] carries the timing and resource numbers so a build can check them, and the
    messages so it can check that no new warning appeared. *)
val compile : t -> dir:string -> project:string -> Report.t Or_error.t

(** Programs [sof] over JTAG. [cable] defaults to the first one jtagconfig reports. *)
val program : t -> sof:string -> ?cable:string -> unit -> unit Or_error.t

(** What's on the JTAG chain. An empty list means nothing is plugged in. jtagconfig exits
    4 and says so, which isn't an error worth reporting.

    This retries. jtagconfig fairly often reports "Unable to read device chain - JTAG chain
    broken" on the first call and then enumerates fine on an immediate second one, so a
    single failed attempt doesn't tell you much. *)
val cables : t -> Cable.t list Or_error.t

(** Converts a .sof to a .pof for [device], which is what you need to program MAX 10
    configuration flash. [pof] is taken relative to the .sof's directory.

    TODO: written but never run. Unlike [compile] and [program], which have been exercised
    against a real board, nothing calls this yet, so the quartus_cpf arguments are only as
    good as the --help output they came from. *)
val to_pof : t -> sof:string -> pof:string -> device:string -> unit Or_error.t
