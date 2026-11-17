open! Base

(** What a design adds to the Quartus project beyond what the board supplies: source files,
    timing constraints, global and instance assignments, and files to write next to the
    project.

    These values combine, so a driver states what it needs without knowing what else is in
    the design. Two instances of one IP contributing the same .qip give one line in the
    .qsf.

    A design does not thread the values through explicitly. A driver calls [contribute]
    while it elaborates, [Rtl_generator] wraps elaboration in [collect], and
    [Constraints] and [Project.emit] read the result. *)

(** One .qsf assignment scoped to a node: a port, a pin, an instance, or a pattern matching
    several. *)
module Instance_assignment : sig
  type t =
    { name : string
    ; value : string
    ; to_ : string
    }
  [@@deriving sexp_of, equal]

  (** One set_instance_assignment line *)
  val to_qsf_line : t -> string
end

(** One memory's share of the device's block RAM. *)
module Block_ram_use : sig
  type t =
    { name : string
    ; width : int
    ; depth : int
    ; blocks : int (** From [Memory.blocks_used]. *)
    }
  [@@deriving sexp_of, equal]
end

type t [@@deriving sexp_of, equal]

val empty : t

(** Appends the later assignments and files after the earlier ones, drops duplicates.

    Raises when the two disagree: two top-level entities, different contents under one file
    name, one global assignment with two values (see [assignment_is_repeatable]), or one
    instance assignment on one target with two values. *)
val combine : t -> t -> t

val concat : t list -> t

(** {1 What a design can contribute} *)

(** An extra Verilog source, as a VERILOG_FILE assignment. The design's own top level is
    already in the project. *)
val verilog_file : string -> t

(** Generated IP, as a QIP_FILE assignment. *)
val qip_file : string -> t

(** An extra source under the assignment its extension represents: VERILOG_FILE for .v,
    SYSTEMVERILOG_FILE for .sv, VHDL_FILE for .vhd and .vhdl, QIP_FILE for .qip, QSYS_FILE
    for .qsys, and MIF_FILE, HEX_FILE and SDC_FILE for .mif, .hex and .sdc. Raises on any
    other extension, naming the ones it knows.

    The path is relative to the project directory, so it names a file [Project.emit] writes
    or copies there, or one reachable through a [search_path]. *)
val source_file : string -> t

(** A directory Quartus searches for a file it cannot find at the path it was given, as a
    SEARCH_PATH assignment. Quartus resolves it, so the directory has to be readable by the
    Quartus process. Under WSL with a Windows install, a path below /mnt/. [Project.emit]
    writes an absolute path relative to the project directory (see
    [relative_search_paths]). Copying the files in with [file_to_copy] keeps the project
    directory self-contained instead. *)
val search_path : string -> t

(** A file on disk to copy into the project directory, so the project holds everything
    Quartus reads. [Project.emit] copies it and reports it like a file it wrote.

    The path is resolved while the emitting program runs, so give an absolute path or one
    relative to that program's working directory. [name] is where the copy ends up
    relative to the project directory, and defaults to the basename. It may include a
    directory, e.g., [~name:"ip/uart.v"].

    The copy makes a Windows Quartus driven from WSL work. The fitter cannot read a path
    on the Linux side, and a path that resolves for [dune build] is not one the fitter
    resolves.

    This adds no assignment. Name the file as a source with [source_file], or let a .qip
    that lists it bring it in. *)
val file_to_copy : ?name:string -> string -> t

(** Memory contents, as a MIF_FILE assignment. *)
val mif_file : string -> t

(** The fitter's placement seed, as a SEED assignment. Placement is randomised from it.
    Record the seed here, with a comment saying how it was chosen, to make a build
    more reproducible. [Toolchain.sweep_seeds] picks one. *)
val seed : int -> t

val sdc : Sdc.t list -> t

(** Any other global assignment, e.g., [~name:"IP_SEARCH_PATHS" ~value:"\"ip/\""]. *)
val global_assignment : name:string -> value:string -> t

(** An assignment about one node instead of the project, e.g.,
    [~name:"FAST_OUTPUT_REGISTER" ~value:"ON" ~to_:"vga_r[*]"]. [to_] is a node name as
    Quartus spells it, so a bus is [data[31..0]] or [data[*]], and a hierarchical path uses
    [|] separators.

    One name applies to as many targets as a design names, so the same name on two targets
    is two lines. The same name and target with two values raises. *)
val instance_assignment : name:string -> value:string -> to_:string -> t

(** [instance_assignment ~name:"VIRTUAL_PIN" ~value:"ON" ~to_]. The fitter places a virtual
    pin on a LAB input instead of a device pin, which is how a block with more ports than
    the board has pins compiles on its own for an area and Fmax number. *)
val virtual_pin : string -> t

(** Replaces TOP_LEVEL_ENTITY. Only one contributor should set it (raises otherwise).

    This does not rename the module [Rtl_generator] emits. A design that sets this is saying
    another entity wraps that module, and it has to supply that entity itself as a
    [generated_file] and a [verilog_file].

    [Rtl_generator] then contributes no [Tristate_wrapper] so every pin of the board stays
    on the top level. On a board with bidirectional pins (which need that wrapper), it
    raises. *)
val top_level_entity : string -> t

(** Pins of the board the top level has no port for, as the .qsf names them, e.g.,
    [sw\[3\]]. [Constraints] writes no assignment for them and drops the timing
    constraints that name nothing else. [Rtl_generator] contributes this for the pins
    a design does not use. Repeats across contributions are dropped. *)
val leave_pins_off : string list -> t

(** A file the design generated to be written next to the project: a .mif, a probe
    manifest, a wrapper .v, etc. It carries contents instead of a path, so
    [Project.emit] writes it into the directory it was given.

    [name] may include a directory, e.g., ["ip/uart.qip"] which [Project.emit] creates.

    The same name twice with the same contents is fine. With different contents it raises,
    since one would overwrite the other and there's no intelligent way to tie-break
    priority. *)
val generated_file : name:string -> contents:string -> t

(** A module for the generated pin wrapper to instantiate beside the core. See
    [Wrapper_instance]. Two different instances with one [instance_name] raise if
    combined. *)
val wrapper_instance : Wrapper_instance.t -> t

(** One memory in block RAM, [blocks] of the device's blocks. Every [`Block] memory and
    every ROM [Memory] builds contributes one, so the design's total can be checked against
    the part (see [Memory.check_design_fits]).

    [combine] keeps every one of these. Two memories with the same name and shape are two
    memories and count twice. *)
val block_ram_use : name:string -> width:int -> depth:int -> blocks:int -> t

(** {1 What the project generator reads back} *)

(** The name and value of each global assignment in contribution order. *)
val assignments : t -> (string * string) list

(** Rewrites each absolute SEARCH_PATH relative to [project_directory], which must be
    absolute. A relative SEARCH_PATH is already relative to the project and is kept.
    [Project.emit] calls this before it writes the .qsf.

    A Windows Quartus driven from WSL cannot read [/mnt/c/...], and a native Linux Quartus
    cannot read [C:/...]. Both resolve a relative path against the project directory.

    Raises if a directory and the project are on different Windows drives, e.g.,
    [/mnt/d/ip] for a project under [/mnt/c/], since no relative path crosses drives. *)
val relative_search_paths : t -> project_directory:string -> t

(** One set_global_assignment line. [Constraints.qsf] renders its own assignments, the
    board's and these through this function. So every line in a .qsf has the same shape and
    the collision check works on names and values throughout. *)
val qsf_line : name:string -> value:string -> string

(** Each instance assignment in contribution order. *)
val instance_assignments : t -> Instance_assignment.t list

val sdc_constraints : t -> Sdc.t list

(** The name and contents of each file to write into the project directory. *)
val files_to_write : t -> (string * string) list

(** The name in the project directory and the path on disk of each file to copy into it. *)
val files_to_copy : t -> (string * string) list

val top_level_entity_override : t -> string option

(** The board's pins the design's top level has no port for, as the .qsf names them,
    e.g., [sw\[3\]]. *)
val pins_left_off : t -> string list

val wrapper_instances : t -> Wrapper_instance.t list

(** Each memory in block RAM, in contribution order. *)
val block_ram_uses : t -> Block_ram_use.t list

(** The sum of [blocks] over [block_ram_uses]. Block RAM that vendor IP uses inside its own
    files is not counted. *)
val block_ram_blocks_used : t -> int

(** Whether a .qsf can carry more than one line for this assignment name. True for the names
    that list files or search paths, where each line adds an entry. False for everything
    else.

    [Constraints.qsf] uses this to reject a name that the board, the device, and the design
    set between them. *)
val assignment_is_repeatable : string -> bool

(** {1 Collecting during elaboration}

    A driver calls [contribute] as it builds signals. *)

(** Adds to the collection in progress. Outside a [collect], the contribution is dropped,
    which is what simulating a design does. A simulation has no project files. *)
val contribute : t -> unit

(** Runs [f] with a fresh collection and returns its result with what it contributed.
    Nests, so an inner [collect] does not leak into an outer one. *)
val collect : (unit -> 'a) -> 'a * t
