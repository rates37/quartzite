open! Core

(** What Quartus said about a compile read in from the structured compile output files.

    Every executable in the flow writes one db/PROJECT.STAGE.qmsg beside its report, e.g.,
    .map.qmsg from Analysis & Synthesis, .fit.qmsg from the Fitter, .sta.qmsg from 
    TimeQuest and .asm.qmsg from the Assembler, etc. Each holds one record per message
    with the severity, a symbolic name, the numeric code Intel's documentation indexes
    by, the tool, and the text as printed.

    The format is undocumented (from what I could find) , so the parser is strict. It
    was written against Quartus Prime Lite 18.1 outputs. *)

type severity =
  | Info
  | Extra_info
  | Warning
  | Critical_warning
  | Error
[@@deriving sexp, compare, equal]

type t =
  { severity : severity
  ; code : int
  ; symbol : string
  ; tool : string
  ; text : string
  }
[@@deriving sexp_of, compare, equal]

(** Parses one .qmsg file.

    Sub-messages, the indented lines Quartus prints under a heading, are flattened into the
    list after their parent. They carry their own codes, and Quartus counts them in its
    summary. *)
val of_qmsg_file : string -> t list Or_error.t

(** Parses every .qmsg in [db_dir], which is the db/ subdirectory of a project directory, not
    output_files/. Files are read in name order, so the result is stable but not necessarily
    in the order the flow produced them.

    [project] restricts the read to PROJECT.*.qmsg. Without it every .qmsg in the directory is
    read, which mixes the messages of two projects that have the same build directory.

    A directory that cannot be read is an error. But a directory with no .qmsg in it is
    not, since a compile that has not run yet has no messages. *)
val of_db_dir : ?project:string -> string -> t list Or_error.t

(** The severity, the code, the text and the tool. The severity leads so a caller scanning for
    lines starting with "Error" still finds them. *)
val to_string_hum : t -> string
