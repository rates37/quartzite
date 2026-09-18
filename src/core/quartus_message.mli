(* quartus_message.mli *)
open! Core

(** What Quartus said about a compile, read from the structured compile output files.

    Every executable in the flow writes one [db/<project>.<stage>.qmsg] beside its report:
    [.map.qmsg] from Analysis & Synthesis, [.fit.qmsg] from the Fitter, [.sta.qmsg] from
    TimeQuest and [.asm.qmsg] from the Assembler. Each holds one record per message, with
    the severity, a symbolic name, the numeric code Intel's documentation indexes by, the
    tool, and the text as printed.

    The format is undocumented, so the parser is strict. It was written against Quartus
    Prime Lite 18.1. *)

type severity =
  | Info
  | Extra_info
  | Warning
  | Critical_warning
  | Error
[@@deriving sexp_of, compare, equal]

type t =
  { severity : severity
  ; code : int (** e.g. 169026, the I/O bank voltage conflict *)
  ; symbol : string (** e.g. "WFIOMGR_FIOMGR_REFER_APPNOTE_447_TOP_LEVEL" *)
  ; tool : string (** "Fitter", "Design Software", "Assembler", ... *)
  ; text : string (** The message as Quartus printed it, arguments substituted. *)
  }
[@@deriving sexp_of, compare, equal]

(** Parses one .qmsg file.

    Sub-messages, the indented lines Quartus prints underneath a heading, are flattened
    into the list after their parent. They carry their own codes, and Quartus counts them
    in the "0 errors, 2 warnings" summary. *)
val of_qmsg_file : string -> t list Or_error.t

(** Parses every .qmsg in [db_dir], which is the [db/] subdirectory of a project
    directory, not [output_files/]. Files are read in name order, so the result is stable
    but not in the order the flow produced them.

    [project] restricts the read to [<project>.*.qmsg]. Without it every .qmsg in the
    directory is read, which mixes the messages of two projects that share a build
    directory.

    A directory that cannot be read is an error. A directory with no .qmsg in it is not,
    as a compile that wasn't run yet has no messages. *)
val of_db_dir : ?project:string -> string -> t list Or_error.t

(** severity, code, text, and the tool. The severity leads so that a caller scanning for
    lines starting with "Error" still finds them. *)
val to_string_hum : t -> string

(** The codes every compile driven by this library emits, whatever the board and whatever
    the design, with the reason each is acceptable in the source.

    [Project.main] adds these to the allowlist a design gives it, so an example lists only
    what it causes itself. [Report.assert_messages_allowed] applies no default of its own:
    a caller that assembles an allowlist by hand includes this list if it wants them. *)
val always_allowed_codes : int list
