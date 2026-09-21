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
  module Device : sig
    type t =
      { index : int
        (** The device's position on the chain, counted from 1 in the order jtagconfig
                lists them. This is what quartus_pgm's [@n] takes. *)
      ; idcode : int (** The JTAG IDCODE, e.g. [0x031050DD]. *)
      ; name : string
        (** jtagconfig's name for the device, e.g. "10M50DA(.|ES)/10M50DC". For display
                only: parts sharing an IDCODE share a name, so a DE2-115's EP4CE115 reads
                as "10CL120(Y|Z)/EP3C120/..". Match on [idcode] through [same_part]
                instead. *)
      }
    [@@deriving sexp_of, equal]
  end

  type t =
    { index : int (** How jtagconfig numbers them, starting at 1. *)
    ; name : string (** e.g. "USB-Blaster [USB-0]". *)
    ; devices : Device.t list
      (** Every device on this cable's chain, in chain order. Empty when the cable is
              there but the chain did not read. A board with a configuration device or a
              second FPGA ahead of its own puts more than one here, which is what
              [Device.index] is for. *)
    }
  [@@deriving sexp_of, equal]

  (** Whether two IDCODEs name the same part. The top four bits are the silicon revision
      and are ignored, so a device module's code matches every revision of its part. *)
  val same_part : int -> int -> bool

  (** The cable and its chain on one line, which is how [quartzite cables] prints it and
      how a JTAG error reports what was found. *)
  val to_string_hum : t -> string

  (** Finds the one device on the chain whose IDCODE is [jtag_idcode], so a caller with a
      board in hand does not have to count positions. Pass [Device_intf.S.jtag_idcode].

      An error if no device matches, listing what was on the chain, and an error if more
      than one does, listing each as the [-cable] and [-device-index] pair that would pick
      it. Two boards with the same part plugged in at once is the second case, and nothing
      here can tell them apart: the user has to say which. *)
  val select : t list -> jtag_idcode:int -> (t * Device.t) Or_error.t

  (** Parses jtagconfig output, exposed so it can be tested: the interesting cases (a
      broken chain, more than one cable, two devices on one chain) are hard to arrange on
      demand and you shouldn't need a board plugged in to check the parsing. *)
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

(** Whether the install is a Windows one run from WSL, judged by [root] being under
    /mnt/. A Windows install can only build in a directory Windows can see; see
    [check_build_directory]. *)
val is_windows_install : t -> bool

(** <root>/../nios2eds/bin, where the Nios II tools that are not under [root] live, or
    [None] if the install has no such directory. *)
val nios2_tools_directory : t -> string option

(** Finds a tool by base name, adding .exe if the install needs it.

    The Nios II tools are split across two directories: some (nios2-terminal) sit in
    <root>/bin64 with everything else, and others (elf2flash, bin2flash) are only in
    <root>/../nios2eds/bin. Both get searched.

    Raises if the tool isn't there, listing the directories it looked in. A tool that
    won't resolve means a broken install, and failing here is easier to understand than an
    exec error further down. *)
val bin : t -> string -> string

(** Deletes [dir]/db/[project].*.qmsg, the structured messages Quartus wrote for this
    project on an earlier run. Files belonging to another project, and everything else in
    db/, are left alone. Does nothing if there is no db/ directory.

    [compile] and [early_timing_estimate] call this before running anything, so every
    message read afterwards comes from the run being judged. A single stage clears less
    than this: its own file and those of the stages it invalidates, leaving the messages
    of the stages still valid. Quartus writes one file per stage and
    leaves the files of stages that do not run, so a mapper error today could otherwise be
    reported alongside a fitter error from last week, and a compile that now succeeds can
    be reported as failed on a message nothing in this run produced.

    Exposed so it can be tested without a compile. *)
val clear_messages : dir:string -> project:string -> unit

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
    messages so it can check that no new warning appeared.

    The project's messages from earlier runs are cleared first, through
    [clear_messages]. *)
val compile
  :  ?on_output:(string -> unit)
  -> t
  -> dir:string
  -> project:string
  -> Report.t Or_error.t

(** {2 One stage at a time}

    A compile is four executables run in order, and each writes what the next one reads:

    {v
      quartus_map   analysis and synthesis   the netlist
      quartus_fit   placement and routing    the placed netlist
      quartus_sta   timing analysis          <project>.sta.rpt
      quartus_asm   the assembler            <project>.sof
    v}

    [compile] runs all four. The four functions below run one each, against whatever the
    previous run of the project left in [dir]. Quartus checks none of this: quartus_sta
    against a fit that no longer matches the RTL reports timing for the old netlist and
    says nothing about it. So the rule is the caller's to keep:

    - changing the RTL, or anything in the .qsf the mapper reads, invalidates all four.
      Run [compile], or [synthesize] then [fit] then [sta] then [assemble].
    - changing a fitter setting or a pin assignment invalidates the fit, and so also the
      timing analysis and the bitstream.
    - {b changing only the .sdc invalidates the timing analysis alone.} [sta] re-analyses
      an existing fit in seconds, which is what makes writing constraints tolerable. The
      .sdc is the only input that can change without the fitter having to run again.
    - the bitstream comes from the fit, so [assemble] is what turns a manual [fit] into a
      .sof.

    Each clears its own [db/<project>.<stage>.qmsg] and those of the stages it
    invalidates, then reads its own back, so the messages returned are the ones that stage
    produced on this run. [on_output] works as it does for [compile]. *)

(** Runs Analysis & Synthesis alone (quartus_map) on [project] in [dir]: no fitter, no
    timing analysis, no assembler. It catches most errors in the RTL and the .qsf in a
    fraction of the time a full compile takes, and produces no bitstream.

    Returns the messages from [db/<project>.map.qmsg], every severity included, so a
    caller can print the warnings or check them against an allowlist. A failure carries
    the errors and critical warnings, as [compile]'s does. *)
val synthesize
  :  ?on_output:(string -> unit)
  -> t
  -> dir:string
  -> project:string
  -> Quartus_message.t list Or_error.t

(** Runs the fitter alone (quartus_fit), placing and routing the netlist [synthesize]
    left. The expensive stage: minutes on a design where the other three are seconds.

    Returns the messages from [db/<project>.fit.qmsg]. Resource usage goes to
    [output_files/<project>.fit.rpt], which [Report.of_output_dir] reads.

    Requires a netlist, so [synthesize] or [compile] has to have run since the RTL last
    changed. quartus_fit on no netlist at all fails; on a stale one it succeeds and places
    the wrong design. *)
val fit
  :  ?on_output:(string -> unit)
  -> t
  -> dir:string
  -> project:string
  -> Quartus_message.t list Or_error.t

(** Runs the timing analyser alone (quartus_sta) against the fit already in [dir], and
    returns what it wrote.

    This is the one worth reaching for. Edit the .sdc, re-emit the project, run this, and
    a constraint that was wrong costs seconds instead of a full compile.

    The report comes from [output_files/<project>.sta.rpt] through
    [Report.timing_of_output_dir], so it carries timing, paths and unconstrained paths.
    The resource figures come from the .fit.rpt beside it when the fitter has written one,
    and are absent otherwise.

    Requires a fit. Against a fit made from different RTL the numbers are for the netlist
    that was placed, not for the one in [dir] now, and nothing reports the mismatch. *)
val sta
  :  ?on_output:(string -> unit)
  -> t
  -> dir:string
  -> project:string
  -> Report.t Or_error.t

(** Runs the assembler alone (quartus_asm), writing [output_files/<project>.sof] from the
    fit already in [dir]. Returns the messages from [db/<project>.asm.qmsg].

    Requires a fit. The assembler reads the placed netlist and nothing else, so a .sof it
    writes is the design the fitter placed. *)
val assemble
  :  ?on_output:(string -> unit)
  -> t
  -> dir:string
  -> project:string
  -> Quartus_message.t list Or_error.t

(** Fmax without a full fit: [synthesize], then quartus_fit --early_place, then [sta].

    What it saves is the fitter, so the saving grows with the design. On the DE10-Lite
    board tour, where synthesis is most of the 30 s a compile takes, it runs in 24 s and
    is barely worth it.

    Quartus 18.1 has no early_timing_estimate flow. quartus_sh rejects the name with
    "Error (293006): Flow or module early_timing_estimate does not exist", and lists
    compile, implement, finalize, recompile, signalprobe, export_database and
    import_database as the flows it has. The three tools that flow drove are still there,
    so this runs them.

    The numbers are estimates, from a placement made to be quick rather than good. They
    are the feedback loop for an RTL change, not a figure to report or to gate a build on.
    A design close to its target has to be compiled to find out whether it closes. That
    applies to the resource figures too: --early_place writes a .fit.rpt, and what it
    counts is the early placement.

    Every stage this runs is a stage a compile runs, so it invalidates the whole compile:
    there is no bitstream at the end of it, and the fit it leaves behind is not one to
    assemble. *)
val early_timing_estimate
  :  ?on_output:(string -> unit)
  -> t
  -> dir:string
  -> project:string
  -> Report.t Or_error.t

(** Compiles [project] once per seed and returns every result with the seed that produced
    it, best Fmax first. Placement is randomised from the seed, so a design that misses
    timing by a little often meets it on another one, and the spread across seeds shows
    how marginal a design is: a single passing build does not.

    Each seed compiles in [<dir>/seeds/seed_<n>], a copy of the project with Quartus'
    output directories left out and a SEED line added to the .qsf. That directory is
    deleted and recreated first. Its compile.log holds what Quartus printed, and
    [on_output] gets one line as each compile starts and finishes.

    Up to [jobs] compiles run at once, defaulting to one per processor and capped at the
    number of seeds. Each copy also gets NUM_PARALLEL_PROCESSORS set to the processors
    divided by [jobs], since a compile with it unset sizes itself to the whole machine.

    An error if [seeds] is empty or repeats a seed, or if any compile fails, naming each
    failed seed and its log. A report with no Fmax for any clock sorts last.

    The seed a build settles on belongs in the design, as [Build_inputs.seed], so the
    build that met timing can be reproduced. *)
val sweep_seeds
  :  ?jobs:int
  -> ?on_output:(string -> unit)
  -> t
  -> dir:string
  -> project:string
  -> seeds:int list
  -> (int * Report.t) list Or_error.t

(** The .qsf a seed sweep compiles: [qsf] with any SEED and NUM_PARALLEL_PROCESSORS
    assignment removed and both appended. Exposed so it can be tested without a compile. *)
val with_seed : qsf:string -> seed:int -> processors:int -> string

(** What [clean] did. *)
module Clean : sig
  type t =
    { removed : string list
      (** What was deleted, relative to the project directory. A directory has a
                trailing slash. *)
    ; kept : (string * string) list
      (** A file [clean] was asked to delete and did not, with the reason. *)
    }
  [@@deriving sexp_of]

  (** One line per entry, which is how [quartzite clean] prints it. *)
  val to_string_hum : t -> string
end

(** Deletes what a build left in [dir]: db/, incremental_db/, output_files/, qdb/,
    greybox_tmp/, simulation/, and the seeds/ directory a sweep compiles in. The generated
    project files stay, so the next compile needs no re-emit.

    [all] also deletes the generated project files, the .qsf, .sdc, .qpf, .v and everything
    a design contributed, leaving the directory empty of quartzite's work.

    Which files those are comes from the [Manifest] that [Project.emit] wrote, so a file
    that was edited by hand since, and any file quartzite never wrote, is left where it is
    and reported in [Clean.kept]. [force] deletes an edited file too, and is the only way
    to clean [all] out of a directory with no manifest, where nothing distinguishes a
    generated file from one the user put there.

    An error if [dir] holds no .qpf, which is the one check that this is a project
    directory rather than something else the user named. Nothing is deleted unless the
    whole job is possible, so a refusal over the files leaves the directories alone. *)
val clean : dir:string -> all:bool -> force:bool -> Clean.t Or_error.t

(** The path of the vsim executable, for running a {!Vendor_sim} script.

    ModelSim-Intel is a component of the Quartus Prime Lite installer rather than part of
    Quartus, so an install may have it or not, and the two do not have to sit together.
    The Lite installer puts it at <root>/../modelsim_ase; a separate install lands in a
    vendor directory of its own, e.g. /mnt/c/intelFPGA/18.1/modelsim_ase alongside a
    Quartus at /mnt/c/intelFPGA_lite/18.1. Both layouts are searched, the one beside
    Quartus first and the rest newest first, and the error lists the directories it
    looked in.

    PATH is looked at last, which is the opposite of [find]. An installer puts every
    ModelSim it installs on PATH, so on a machine with two the first one there is
    whichever was installed first, and an older ModelSim has no simulation library for a
    device a newer Quartus supports: vsim 10.1d from Altera 13.1 fails a MAX 10 design
    with "(vsim-19) Failed to access library 'fiftyfivenm_ver'".

    ASE is a 32-bit build, so the executables are under win32aloem or linuxaloem rather
    than bin64.

    TODO: only a Windows ModelSim found through the vendor directories has been used. The
    linuxaloem and win64 names, and an install sitting beside Quartus, are untried. *)
val vsim : t -> string Or_error.t

(** Runs [script], a .do file in [dir], under vsim in batch mode.

    [script] is a bare filename, resolved by vsim against [dir], for the same reason every
    other function here passes one: a Windows install under WSL cannot open a /mnt/c path
    given as an argument.

    ModelSim exits 0 on a testbench that failed to compile, so the transcript decides:
    any "** Error" or "** Fatal" line is a failure, and the error carries them.
    [on_output] works as it does for [compile].

    [Vendor_sim.Make.emit] writes the script and the testbench it compiles. *)
val simulate
  :  ?on_output:(string -> unit)
  -> t
  -> dir:string
  -> script:string
  -> unit Or_error.t

(** Writes a Quartus archive of [project] in [dir] and returns its path. A .qar holds the
    project files and every source they name, which is what you send to a colleague or to
    vendor support. Quartus opens one with Project > Restore Archived Project.

    [output] names the file, relative to [dir], and defaults to <project>.qar. An existing
    file of that name is overwritten. [include_output] adds the compilation database and
    the output files, which makes the archive much larger and is what reproduces a specific
    compile rather than the design.

    quartus_sh runs Analysis & Elaboration while archiving unless the project has a
    compilation database already, so this takes as long as a synthesis run on a project
    that has never been compiled. *)
val archive
  :  ?on_output:(string -> unit)
  -> t
  -> dir:string
  -> project:string
  -> ?output:string
  -> ?include_output:bool
  -> unit
  -> string Or_error.t

(** The lowest Fmax across the report's clocks, restricted where the report gives it,
    which is what [sweep_seeds] ranks by. [None] if no clock has one. *)
val slowest_fmax_mhz : Report.t -> float option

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

(** Programs [sof] over JTAG.

    Which device gets configured is settled in one of three ways. Given [jtag_idcode],
    [Device_intf.S.jtag_idcode] for the board being programmed, the chain is enumerated and
    the one device carrying that IDCODE is used, whichever cable it is on and wherever it
    sits on that cable's chain. [cable] and [device_index] override that, each on its own:
    [cable] is a number or a name as [cables] reports it, and [device_index] a position on
    the chain. With neither an IDCODE nor an override, this programs device 1 on cable 1.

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
  -> ?jtag_idcode:int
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
    [to_jic]. Which of the two a board wants is [Device_intf.S.configuration_image].

    A file already at [pof] is deleted first, so a read-only one is replaced too. dune
    leaves the files of a build target read-only, and the MAX 10 assembler writes a .pof
    of its own beside the .sof, which quartus_cpf otherwise fails to overwrite with
    "Error (210006): Can't save or open file". [to_jic] does the same. *)
val to_pof : t -> sof:string -> pof:string -> unit Or_error.t

(** Converts a .sof to a .jic, the image a Cyclone loads from an external EPCS or EPCQ
    serial configuration device. [configuration_device] is that device, e.g. "EPCS64".
    [device] is the FPGA that hosts the serial flash loader, as its full ordering code,
    e.g. "EP4CE115F29C7". [jic] is taken relative to the .sof's directory. *)
val to_jic
  :  t
  -> sof:string
  -> jic:string
  -> device:string
  -> configuration_device:string
  -> unit Or_error.t

(** Converts [sof] into the image [configuration_image] names, written next to it with the
    same base name, and returns the image's path. [`Pof] is [to_pof]. [`Jic d] is
    [to_jic] with [d] as the configuration device and [device] as the FPGA. Pass
    [Device_intf.S.configuration_image] and the board's [device], so a caller flashing a
    board does not need to know which image its device loads. *)
val to_configuration_image
  :  t
  -> sof:string
  -> configuration_image:[ `Pof | `Jic of string ]
  -> device:string
  -> string Or_error.t

(** Programs a configuration image, a .pof or a .jic, into flash, so the the design
    still runs after a power cycle.

    Slower than [program]: a .pof for a 10M50 takes about 45 seconds, and a .jic into
    the DE2-115's EPCS64 about 75, against the second or two a .sof takes. Note: flash
    has a limited number of program/erase cycles, so this must be explicitly requested,
    as opposed to happening automatically with [program].

    [jtag_idcode], [cable] and [device_index] select the device as they do for [program].
    [on_output] works as it does for [compile]. *)
val program_flash
  :  ?on_output:(string -> unit)
  -> t
  -> image:string
  -> ?cable:string
  -> ?device_index:int
  -> ?jtag_idcode:int
  -> unit
  -> unit Or_error.t

(** The quartus_pgm operation letters for a configuration image, chosen from its
    extension: "P" for a .pof, "IPV" for a .jic. Exposed so it can be tested, since
    checking the rest of [program_flash] needs a board.

    A .jic needs the extra letters because it is programmed indirectly. I configures the
    FPGA with a serial flash loader first, and V reads the flash back, which is cheap
    next to writing it and is the evidence that the loader path actually worked. *)
val flash_operations : string -> string Or_error.t
