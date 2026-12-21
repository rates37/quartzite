open! Core

(** Finding a Quartus install and driving its command-line tools.

    {2 WSL}

    A Quartus install under /mnt/ is a Windows install driven from WSL and this has two
    implications: WSL does not translate arguments, so a .exe given /mnt/c/foo/bar.sof
    cannot open it: every tool runs with its working directory set to the file's directory
    and takes a bare filename. Keep that property. Quartus also cannot build outside /mnt/,
    so [check_build_directory] rejects a project on the Linux side of WSL before a compile
    starts.

    [on_output] takes each line of a tool's output as it arrives, which is what makes a slow
    compile distinguishable from a hung one. It defaults to echoing to stderr. Pass
    [~on_output:ignore] for silence. *)

type t

(** The JTAG chain as jtagconfig reports it. *)
module Cable : sig
  module Device : sig
    type t =
      { index : int
        (** Position on the chain from 1, in the order jtagconfig lists them. *)
      ; idcode : int
      ; name : string (** jtagconfig's name, e.g., "10M50DA(.|ES)/10M50DC". *)
      }
    [@@deriving sexp_of, equal]
  end

  type t =
    { index : int
    ; name : string (** The cable name quartus_pgm -c takes. *)
    ; devices : Device.t list (** Empty when the chain did not read. *)
    }
  [@@deriving sexp_of, equal]

  (** Whether two IDCODEs are the same part, ignoring the top four bits. Those four are the
      silicon revision, which differs between production runs of one part. *)
  val same_part : int -> int -> bool

  val to_string_hum : t -> string

  (** The one device whose IDCODE is the board's. Errors if nothing matches, which usually
      means the board is unpowered or unplugged, and when several do, listing the -cable and
      -device-index arguments that would pick each.

      The match is on IDCODE and not on name, because several parts share an IDCODE and
      jtagconfig names only some of them. An EP4CE115 reads as
      "10CL120(Y|Z)/EP3C120/..". *)
  val select : t list -> jtag_idcode:int -> (t * Device.t) Or_error.t

  (** Parses jtagconfig output, exposed so it can be tested. *)
  val parse : string -> t list
end

(** {1 Finding an install} *)

(** Finds a Quartus install.

    [hint], which is what -quartus-root sets or the env variable QUARTUS_ROOTDIR is
    used the same way. Either may name the install directory or the quartus directory
    inside it, and either gives an error when there is no Quartus there.

    Otherwise PATH is checked, then these directories, and the highest version wins:

    {v
      /opt/{intelFPGA_lite,intelFPGA,altera}/<version>/quartus
      $HOME/{intelFPGA_lite,intelFPGA,altera}/<version>/quartus
      /mnt/c/{intelFPGA_lite,intelFPGA,altera}/<version>/quartus     (WSL)
      /mnt/d/{intelFPGA_lite,intelFPGA,altera}/<version>/quartus     (WSL)
    v}

    That list is short and hardcoded. Only the vendor directories themselves are read.
    An install anywhere else needs QUARTUS_ROOTDIR or -quartus-root.

    A candidate counts only if quartus_sh is under it. *)
val find : ?hint:string -> unit -> t Or_error.t

(** The quartus directory. *)
val root : t -> string

(** e.g., "18.1.0", read from <root>/version.txt. *)
val version : t -> string

(** Whether this is a Windows install run from WSL judged by [root] being under /mnt/. *)
val is_windows_install : t -> bool

(** <root>/../nios2eds/bin, where the Nios II tools outside [root] live, or [None] when the
    install has no such directory. *)
val nios2_tools_directory : t -> string option

(** Finds a tool by base name, adding .exe where the install needs it.

    The Nios II tools are split across two directories: nios2-terminal sits in <root>/bin64
    with everything else, while elf2flash and bin2flash are only in
    <root>/../nios2eds/bin. system-console and the Platform Designer tools, e.g.,
    qsys-generate, are in <root>/sopc_builder/bin.

    Raises when the tool is absent. *)
val bin : t -> string -> string

(** Deletes [dir]/db/PROJECT.*.qmsg, the structured messages from an earlier run. Files of
    another project, and the rest of db/, are left alone. Does nothing without a db/
    directory.

    [compile] and [early_timing_estimate] call this before running anything, so every
    message read afterwards comes from the run being judged. Quartus writes one file per
    stage and leaves the files of stages that did not run.

    Exposed so it can be tested without a compile. *)
val clear_messages : dir:string -> project:string -> unit

(** {1 Compiling} *)

(** Runs a full compile of PROJECT in [dir] and reads back what Quartus reported.

    Quartus prints the reason for a failure a couple of hundred lines above its summary, so
    a failed compile's error contains the errors and critical warnings from the db/*.qmsg
    files. Falls back to a scan of the output for lines starting with "Error" or "Critical
    Warning" when a stage errored before writing to file(s).

    A compile that finishes is not a compile that worked. The [Report.t] contains the timing
    and resource numbers for a build to check, and the messages so it can check that no new
    warning appeared. *)
val compile
  :  ?on_output:(string -> unit)
  -> t
  -> dir:string
  -> project:string
  -> Report.t Or_error.t

(** {2 One stage at a time}

    A compile is four executables in order, each one produces what the next stage uses:

    {v
      quartus_map   analysis and synthesis   the netlist
      quartus_fit   placement and routing    the placed netlist
      quartus_sta   timing analysis          <project>.sta.rpt
      quartus_asm   the assembler            <project>.sof
    v}

    [compile] runs all four. The functions below run one each, against whatever the previous
    run left in [dir]. Quartus doesn't verify the output of one stage is current / inline with
    the current source code. So the role is on the caller to manage/track:

    - changing the RTL, or anything in the .qsf the mapper reads, invalidates all four
    - changing a fitter setting or a pin assignment invalidates the fit, the
      timing analysis, and the bitstream
    - {b changing only the .sdc invalidates only the timing analysis.} The .sdc is the only
      input that can change without the fitter running again
    - the bitstream comes from the fit, so [assemble] turns a manual [fit] into a .sof

    Each stage clears its own db/PROJECT.STAGE.qmsg and those of the stages it invalidates,
    then reads its own back, so the messages returned are from this run. *)

(** Analysis and synthesis alone: no fitter, timing analysis, or assembler. It catches
    most errors in the RTL and the .qsf, and produces no bitstream. Returns every message
    from db/PROJECT.map.qmsg, at every severity. *)
val synthesize
  :  ?on_output:(string -> unit)
  -> t
  -> dir:string
  -> project:string
  -> Quartus_message.t list Or_error.t

(** The fitter alone, placing and routing the netlist that [synthesize] left. Resource usage
    goes to output_files/PROJECT.fit.rpt.

    Requires a netlist, so [synthesize] or [compile] must have run since the RTL last
    changed. With no netlist present it fails. If a stale one is present it will succeed and
    place the wrong (outdated) design. *)
val fit
  :  ?on_output:(string -> unit)
  -> t
  -> dir:string
  -> project:string
  -> Quartus_message.t list Or_error.t

(** The timing analyser alone run against the fit already in [dir], and the report it wrote.

    Resource figures come from the .fit.rpt beside it where the fitter has written one and
    are absent otherwise.

    Requires a fit. Against a fit made from different RTL, the numbers describe the netlist
    that was placed, and nothing reports the mismatch. *)
val sta
  :  ?on_output:(string -> unit)
  -> t
  -> dir:string
  -> project:string
  -> Report.t Or_error.t

(** Runs the assembler, writing output_files/PROJECT.sof from the fit already in [dir].
    Requires a fit. The assembler reads only the placed netlist. *)
val assemble
  :  ?on_output:(string -> unit)
  -> t
  -> dir:string
  -> project:string
  -> Quartus_message.t list Or_error.t

(** Fmax without a full fit: [synthesize], then quartus_fit --early_place, then [sta].

    Every stage this runs is similar to the ones a compile runs, so it invalidates the
    whole compile. There is no bitstream at the end, and the fit it leaves is not one
    to assemble. Will save some time, but not much on smaller designs.*)
val early_timing_estimate
  :  ?on_output:(string -> unit)
  -> t
  -> dir:string
  -> project:string
  -> Report.t Or_error.t

(** {2 Running only the stale stages}

    Quartus records what each stage reads in db/. [first_stale] asks which stage is the
    first one whose inputs have changed, and [compile_from] runs that stage and the ones
    after it. Quartus compares contents (not timestamps), so re-emitting a project with the
    same contents leaves every stage current.

    Example:

    {v
      nothing changed, or the same files rewritten   nothing stale
      a pin location, an IO_STANDARD, the SEED       from the fitter
      the .sdc, even a comment in it                 from synthesis
      the Verilog, even a comment in it              from synthesis
    v}

    A changed .sdc reruns everything. Quartus lists the .sdc among the project's source
    files. The fitter is timing driven, so a fit made against old constraints is a legal
    but different result anyway. To analyse timing against the old fit, use [sta]. *)

module Stage : sig
  (** In the order [compile] runs them. *)
  type t =
    | Synthesis
    | Fit
    | Assembler
    | Timing
  [@@deriving sexp_of, compare, equal, enumerate]
end

(** Reads the answer of Quartus' [determine_smart_action]: [None] when every stage quartzite
    runs is current. [DRC] and [EDA] name stages after timing analysis that quartzite
    does not run, so they read as [None]. An answer not in the list reads as [Synthesis].
    Exposed so it can be tested without Quartus. *)
val stage_of_smart_action : string -> Stage.t option

(** The first stage of PROJECT in [dir] whose inputs have changed since it last ran, or
    [None] when the outputs there are current. A directory with no compile in it gives
    [Some Synthesis]. Writes nothing into [dir]. *)
val first_stale : t -> dir:string -> project:string -> Stage.t option Or_error.t

(** Runs [from] and every stage after it, then reads the report. [None] runs nothing and
    reads the report the last compile left. [Some Synthesis] is [compile].

    Each stage clears only its own messages, so the report holds the messages of the stages
    that ran now and of the ones that ran before and are still current. *)
val compile_from
  :  ?on_output:(string -> unit)
  -> t
  -> dir:string
  -> project:string
  -> from:Stage.t option
  -> Report.t Or_error.t

(** Compiles PROJECT once per seed and returns each result with the seed that produced it,
    best Fmax first.

    Placement is randomised from the seed, so a design that only just misses timing might
    meet it on another seed, and the spread across seeds shows how marginal a design is.

    Each seed compiles in <dir>/seeds/seed_<n>, a copy of the project without Quartus'
    output directories and with a SEED line added to the .qsf. That directory is deleted and
    recreated first, and its compile.log holds what Quartus printed. Up to [jobs] compiles
    run at once, defaulting to one per processor and capped at the number of seeds. Each
    copy gets NUM_PARALLEL_PROCESSORS set to the processors divided by [jobs], since a
    compile with it unset sizes itself to the whole machine.

    Errors on an empty seed list, a repeated seed, or any failed compile, naming each failed
    seed and its log. A report with no Fmax for any clock sorts last.

    The seed a build settles on belongs in the design, as [Build_inputs.seed], so the build
    that met timing can be reproduced. *)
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

(** {1 Housekeeping} *)

(** What [clean] did. *)
module Clean : sig
  type t =
    { removed : string list
      (** What was deleted relative to the project directory. A directories have a
          trailing slash. *)
    ; kept : (string * string) list
      (** Each file [clean] was asked to delete and did not, with the reason. *)
    }
  [@@deriving sexp_of]

  (** One line per entry as [quartzite clean] prints it. *)
  val to_string_hum : t -> string
end

(** Deletes what a build left in [dir]: db/, incremental_db/, output_files/, qdb/,
    greybox_tmp/, simulation/, and the seeds/ directory a sweep compiles in. The generated
    project files stay, so the next compile doesn't need to re-emit.

    [all] also deletes the generated project files, the .qsf, .sdc, .qpf, .v and whatever
    the design contributed. Which files those are comes from the [Manifest] that
    [Project.emit] wrote, so a file edited by hand since, or one quartzite never wrote, is
    left alone and reported in [Clean.kept]. [force] deletes an edited file too, and is the
    only way to clean [all] out of a directory with no manifest, where nothing separates a
    generated file from one the user put there.

    Errors when [dir] holds no .qpf. *)
val clean : dir:string -> all:bool -> force:bool -> Clean.t Or_error.t

(** {1 Simulation} *)

(** The path of the vsim executable, for running a [Vendor_sim] script.

    ModelSim-Intel is a component of the Quartus Prime Lite installer and not part of
    Quartus, so an install may or may node have it. They might not be in same directory. 
    The Lite installer puts it at <root>/../modelsim_ase. A separate install lands in a
    vendor directory of its own, e.g., /mnt/c/intelFPGA/18.1/modelsim_ase beside a Quartus
    at /mnt/c/intelFPGA_lite/18.1. Both layouts are searched, the one beside Quartus first
    and the rest newest first, and the error lists the directories it looked in.

    ASE is a 32-bit build, so its executables are under win32aloem or linuxaloem rather than
    bin64. *)
val vsim : t -> string Or_error.t

(** Runs [script], a .do file in [dir], under vsim in batch mode. [script] is a bare
    filename that vsim resolves against [dir].

    ModelSim exits zero on a testbench that failed to compile, so the transcript decides:
    the output is scanned for "** Error" and "** Fatal". *)
val simulate
  :  ?on_output:(string -> unit)
  -> t
  -> dir:string
  -> script:string
  -> unit Or_error.t

(** {1 Archiving} *)

(** Writes a .qar of the project and returns its path. [output] defaults to PROJECT.qar in
    [dir]. [include_output] adds the compile output, which makes the archive much larger and
    lets someone else read the reports without compiling. *)
val archive
  :  ?on_output:(string -> unit)
  -> t
  -> dir:string
  -> project:string
  -> ?output:string
  -> ?include_output:bool
  -> unit
  -> string Or_error.t

(** {1 Odds and ends} *)

(** The lowest Fmax over every clock in the report, preferring each clock's restricted
    figure. *)
val slowest_fmax_mhz : Report.t -> float option

(** [Ok ()] unless this is a Windows install and [dir] resolves outside /mnt/. Every
    function that runs a tool in a directory calls this first. *)
val check_build_directory : t -> dir:string -> unit Or_error.t

(** {1 Programming} *)

(** Programs the board over JTAG with a .sof. This configures the FPGA directly, takes a
    second or two, and lasts until the board loses power. For a design that survives a power
    cycle, convert it with [to_configuration_image] and use [program_flash].

    With [jtag_idcode], [Cable.select] finds the cable and device. [cable] and
    [device_index] override that, for a chain holding two of the same part.

    jtagconfig sometimes reports "JTAG chain broken" on the first call and enumerates
    correctly on the second, so this retries. *)
val program
  :  t
  -> sof:string
  -> ?cable:string
  -> ?device_index:int
  -> ?jtag_idcode:int
  -> unit
  -> unit Or_error.t

(** Every cable jtagconfig reports, with the devices on each chain. An empty list means
    nothing is plugged in, which is not an error. *)
val cables : t -> Cable.t list Or_error.t

(** Converts an .sof to a .pof. [pof] is taken relative to the .sof's directory.

    No configuration device is named, and quartus_cpf rejects the part if one is
    ("Configuration device 10M50DAF484 is illegal"). A Cyclone loads from an external serial
    device instead, which is [to_jic]. [Device_intf.S.configuration_image] says which a
    board takes.

    A file already at [pof] is deleted first, so a read-only one is replaced too. dune
    leaves the files of a build target read-only, and the MAX 10 assembler writes a .pof of
    its own beside the .sof, which quartus_cpf otherwise fails to overwrite with
    "Error (210006): Can't save or open file". *)
val to_pof : t -> sof:string -> pof:string -> unit Or_error.t

(** Converts an .sof to a .jic, the image a Cyclone loads from an external EPCS or EPCQ
    serial configuration device. [configuration_device] is that device, e.g., "EPCS64".
    [device] is the FPGA hosting the serial flash loader, as its full ordering code, e.g.,
    "EP4CE115F29C7". [jic] is taken relative to the .sof's directory. *)
val to_jic
  :  t
  -> sof:string
  -> jic:string
  -> device:string
  -> configuration_device:string
  -> unit Or_error.t

(** Converts [sof] into the image [configuration_image] names, written beside it with the
    same base name and returns its path. Pass [Device_intf.S.configuration_image] and the
    board's [device] so a caller flashing a board doesn't need either. *)
val to_configuration_image
  :  t
  -> sof:string
  -> configuration_image:[ `Pof | `Jic of string ]
  -> device:string
  -> string Or_error.t

(** Writes a configuration image, a .pof or a .jic, into flash, so the design still runs
    after a power cycle.

    Slower than [program]: a .pof for a 10M50 takes about 45 seconds and a .jic into the
    DE2-115's EPCS64 about 75, against the second or two an .sof program takes. Flash also
    has a limited number of program and erase cycles. That's why this must be asked for
    explicitly and [program] never does it automatically.

    [jtag_idcode], [cable] and [device_index] select the device as they do for [program]. *)
val program_flash
  :  ?on_output:(string -> unit)
  -> t
  -> image:string
  -> ?cable:string
  -> ?device_index:int
  -> ?jtag_idcode:int
  -> unit
  -> unit Or_error.t

(** The quartus_pgm operation letters for an image: "P" for a .pof, "IPV" for a .jic, which
    is an indirect program and verify through the FPGA. Errors on any other extension. *)
val flash_operations : string -> string Or_error.t
