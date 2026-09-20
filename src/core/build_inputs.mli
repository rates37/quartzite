(* build_inputs.mli *)
open! Base

(** What a design adds to the Quartus project beyond what the board supplies: extra
    source files, timing constraints, global and instance assignments, and files that
    have to be written out next to the project.

    A monoid. A driver states its own requirements without knowing what else
    is in the design, and the requirements combine. Two instances of the same IP
    contributing the same .qip give one line in the .qsf, not two.

    A design does not thread these values through itself. A driver calls [contribute]
    while it elaborates, [Rtl_generator] wraps elaboration in [collect], and
    [Constraints] and [Project.emit] consume the result. *)

(** One .qsf assignment scoped to a node: a port, a pin, an instance or a wildcard
    pattern matching several of them. *)
module Instance_assignment : sig
  type t =
    { name : string
    ; value : string
    ; to_ : string
    }
  [@@deriving sexp_of, equal]

  (** One [set_instance_assignment] line. The only place an instance assignment a design
      contributed becomes text. *)
  val to_qsf_line : t -> string
end

type t [@@deriving sexp_of, equal]

val empty : t

(** Later assignments and files are appended after earlier ones, and duplicates are
    dropped. Raises if the two disagree about the top-level entity, put different contents
    under one file name in the project, set one global assignment to two values
    (see [assignment_is_repeatable]), or set one instance assignment on one target to
    two values. *)
val combine : t -> t -> t

val concat : t list -> t

(** {1 What a design can contribute} *)

(** An extra Verilog source, as a VERILOG_FILE assignment. The design's own top level is
    already in the project and does not need this. *)
val verilog_file : string -> t

(** Generated IP, as a QIP_FILE assignment. *)
val qip_file : string -> t

(** An extra source, under the assignment name its extension implies: VERILOG_FILE for
    [.v], SYSTEMVERILOG_FILE for [.sv], VHDL_FILE for [.vhd] and [.vhdl], QIP_FILE for
    [.qip], QSYS_FILE for [.qsys], and MIF_FILE, HEX_FILE and SDC_FILE for [.mif], [.hex]
    and [.sdc]. Raises on an extension not in that list, naming the ones it knows. A
    Verilog header is not a source and does not go here: Quartus finds it through a
    [search_path].

    The path is relative to the project directory, so it names a file [Project.emit]
    writes or copies there, or one reachable through a [search_path]. *)
val source_file : string -> t

(** A directory Quartus searches for a file it has been told to read but cannot find at
    the path given, as a SEARCH_PATH assignment. Quartus resolves it, not this library, so
    the directory has to be readable by the Quartus process: under WSL with a Windows
    install that means a path below [/mnt/]. Copying the files in with [file_to_copy]
    keeps the project directory self-contained and avoids the question. *)
val search_path : string -> t

(** A file on disk to copy into the project directory, so that the project holds
    everything Quartus reads. [Project.emit] does the copying and reports the file the way
    it reports one it wrote.

    The path is resolved when the emitting program runs, not when it is compiled, so it is
    either absolute or relative to that program's working directory. [name] is where the
    copy lands relative to the project directory, and defaults to the basename. It may
    carry a directory, e.g. [~name:"ip/uart.v"].

    Copying is what makes a Windows Quartus driven from WSL work: the fitter cannot read
    a path on the Linux side, and a path that resolves for [dune build] is not one it
    resolves for the fitter.

    This contributes no assignment. The file is named as a source by [source_file], or
    read through a [.qip] that lists it. *)
val file_to_copy : ?name:string -> string -> t

(** Memory initialisation contents, as a MIF_FILE assignment. The file itself normally
    comes from [generated_file]. *)
val mif_file : string -> t

(** The fitter's placement seed, as a SEED assignment. Placement is randomised from it.
    Record the seed here, with a comment saying how it was chosen, for a build to be
    reproducible. [Toolchain.sweep_seeds] is how to choose one. *)
val seed : int -> t

val sdc : Sdc.t list -> t

(** Any other .qsf line, e.g. [~name:"IP_SEARCH_PATHS" ~value:"\"ip/\""]. Quotes are the
    caller's, since Quartus wants them on some values and not others. *)
val global_assignment : name:string -> value:string -> t

(** An assignment about one node rather than about the project, e.g.
    [~name:"FAST_OUTPUT_REGISTER" ~value:"ON" ~to_:"vga_r[*]"]. [to_] is a node name as
    Quartus spells it, so a bus is [data[31..0]] or [data[*]] and a hierarchical path
    has [|] separators. Quotes are the caller's, as for [global_assignment].

    One name applies to as many targets as a design names, so the same name to two
    targets is two lines. The same name and target with two values raises. *)
val instance_assignment : name:string -> value:string -> to_:string -> t

(** [instance_assignment ~name:"VIRTUAL_PIN" ~value:"ON" ~to_]. A virtual pin is fitted
    to a LAB input rather than to a device pin, which is how a block larger than the
    board's pin count compiles on its own for an area and Fmax number. The block still
    needs a top level, and every port of it that is not virtual still needs a location.
*)
val virtual_pin : string -> t

(** Replaces TOP_LEVEL_ENTITY. Exactly one contributor may set this, and two is an error
    naming both, because it means two things each believe they own the top level.

    This does not rename the module [Rtl_generator] emits. A design that sets this is
    saying some other entity wraps that module, and it has to supply that entity itself,
    as a [generated_file] and a [verilog_file]. *)
val top_level_entity : string -> t

(** A file the design generated that has to be written next to the project: a .mif, a
    probe manifest, a wrapper .v. Carried as contents rather than as a path, so
    [Project.emit] writes it into whatever directory it was given.

    The name may carry a directory, e.g. ["ip/uart.qip"], which [Project.emit] creates.

    Contributing the same name twice with the same contents is fine. With different
    contents it raises, as one would silently overwrite the other. *)
val generated_file : name:string -> contents:string -> t

(** {1 What the project generator reads back} *)

(** Name and value of each global assignment, in contribution order. *)
val assignments : t -> (string * string) list

(** One [set_global_assignment] line. The only place a global assignment becomes text:
    [Constraints.qsf] renders its own assignments, the board's and these through it, so
    every line in a .qsf has the same shape and the collision check works on names and
    values throughout. *)
val qsf_line : name:string -> value:string -> string

(** Each instance assignment, in contribution order. *)
val instance_assignments : t -> Instance_assignment.t list

val sdc_constraints : t -> Sdc.t list

(** Name and contents of each file to write into the project directory. *)
val files_to_write : t -> (string * string) list

(** Name in the project directory and path on disk of each file to copy into it. *)
val files_to_copy : t -> (string * string) list

val top_level_entity_override : t -> string option

(** Whether a .qsf may carry more than one line for this assignment name. True for the
    names that list files or search paths, where each line adds one entry. False for
    everything else, where Quartus keeps the last value it reads and a second value means
    the first never reaches the fitter.

    [Constraints.qsf] uses this to reject a name set to two values by the board, the
    device and the design between them. *)
val assignment_is_repeatable : string -> bool

(** {1 Collecting during elaboration}

    A driver calls [contribute] as it builds signals. The alternative, returning
    [Signal.t * Build_inputs.t] from every driver, puts the plumbing on the design
    instead of on the library: a design instantiating a PLL would have to combine values
    by hand, and forgetting to would silently drop the constraints that make the PLL's
    clock domain analysed at all. *)

(** Adds to the collection in progress. Outside a [collect] the contribution is dropped,
    which is what simulating a design does: a simulation has no project files. *)
val contribute : t -> unit

(** Runs [f] with a fresh collection and returns what it contributed alongside its
    result. Nests, so an inner [collect] does not leak into an outer one. *)
val collect : (unit -> 'a) -> 'a * t
