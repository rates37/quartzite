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

(** Runs a full compile of [project] in [dir], and reads back what Quartus reported on it.

    A compile takes minutes, so [on_output] is called with each line as Quartus writes it
    rather than at the end. It defaults to echoing to stderr, which is what makes a slow
    compile distinguishable from a hung one. Pass your own to send it somewhere else, and
    [~on_output:ignore] for silence.

    Quartus tends to print the actual reason for a failure a couple of hundred lines above
    its summary. A failed compile's error therefore carries the critical warnings and
    errors from the structured [db/*.qmsg] files, falling back to a scan of the output for
    lines starting with "Error" or "Critical Warning" when a stage died before writing
    any.

    A compile that finishes still isn't necessarily a compile that worked. The returned
    [Report.t] carries the timing and resource numbers so a build can check them, and the
    messages so it can check that no new warning appeared. *)
val compile
  :  ?on_output:(string -> unit)
  -> t
  -> dir:string
  -> project:string
  -> Report.t Or_error.t

(** Checks that a Windows Quartus install can open files in [dir], resolving symlinks
    first. Every function below that hands Quartus a directory calls this before running
    anything.

    A Windows install cannot build on the Linux side of WSL. The working directory a
    Windows executable inherits there is a \\wsl$\... path, and the failure surfaces as a
    Quartus error about a path a few hundred lines into the fitter log. A Linux install
    has no such restriction, so this passes for one.

    Exposed so a CLI can check before doing minutes of work, and so it can be tested
    without a compile. *)
val check_build_directory : t -> dir:string -> unit Or_error.t

(** Programs [sof] over JTAG. [cable] defaults to the first one jtagconfig reports.

    [device_index] is a position on the JTAG chain, the number [cables] reports against
    each device. It defaults to 1, the first device on the chain. A board with another
    device ahead of the FPGA, or a chain with two boards on it, needs the right position
    passed.

    A failure carries what [cables] says about the chain, since that is usually where the
    reason is.

    This configures the FPGA directly, which takes a second or two and lasts until the
    board loses power. To make a design survive a power cycle, convert it with
    [to_pof] or [to_jic] and use [program_flash]. *)
val program
  :  t
  -> sof:string
  -> ?cable:string
  -> ?device_index:int
  -> unit
  -> unit Or_error.t

(** What's on the JTAG chain. An empty list means nothing is plugged in. jtagconfig exits
    4 and says so, which isn't an error worth reporting.

    This retries. jtagconfig fairly often reports "Unable to read device chain - JTAG chain
    broken" on the first call and then enumerates fine on an immediate second one, so a
    single failed attempt doesn't tell you much. *)
val cables : t -> Cable.t list Or_error.t

(** Converts a .sof to a .pof. the image that gets loaded out of configuration
    flash at power-up. [pof] is taken relative to the .sof's directory.

    A MAX 10 needs no configuration device named: the flash is on the same die, and
    quartus_cpf rejects the part if you try ("Configuration device 10M50DAF484 is
    illegal"). A Cyclone loads from an external serial device instead, which is
    [to_jic]. Which of the two a board wants is [Device_intf.S.configuration_image]. *)
val to_pof : t -> sof:string -> pof:string -> unit Or_error.t

(** Converts a .sof to a .jic, the image a Cyclone loads from an external EPCS or EPCQ
    serial configuration device. [configuration_device] is that device, e.g. "EPCS64".
    [device] is the FPGA that hosts the serial flash loader, e.g. "EP4CE115". [jic] is
    taken relative to the .sof's directory.

    TODO: half verified. quartus_cpf 18.1 accepts both names, but no Cyclone .sof has
    been tested yet. *)
val to_jic
  :  t
  -> sof:string
  -> jic:string
  -> device:string
  -> configuration_device:string
  -> unit Or_error.t

(** Programs a configuration image, a .pof or a .jic, into flash, so the the design
    still runs after a power cycle.

    Slower than [program]: a .pof for a 10M50 takes about 45 seconds against the second
    or two a .sof takes. Note: flash has a limited number of program/erase cycles, so
    this must be explicitly requested, as opposed to happening automatically with 
    [program].

    [cable] defaults to the first one jtagconfig reports and [device_index] to 1, the
    first device on the JTAG chain. [on_output] works as it does for [compile]. *)
val program_flash
  :  ?on_output:(string -> unit)
  -> t
  -> image:string
  -> ?cable:string
  -> ?device_index:int
  -> unit
  -> unit Or_error.t

(** The quartus_pgm operation letters for a configuration image, chosen from its
    extension: "P" for a .pof, "IPV" for a .jic. Exposed so it can be tested, since
    checking the rest of [program_flash] needs a board.

    A .jic needs the extra letters because it is programmed indirectly. I configures the
    FPGA with a serial flash loader first, and V reads the flash back, which is cheap
    next to writing it and is the evidence that the loader path actually worked. *)
val flash_operations : string -> string Or_error.t
