open! Core

(** A long-lived system-console process, driven over its stdin and stdout.

    system-console is Quartus' TCL shell for debug services on a running FPGA: JTAG to
    Avalon masters, In-System Sources and Probes, etc. It takes a few seconds to
    start. A command sent to one already running returns in a few milliseconds. So a
    [t] starts the process once and sends every command to it.

    Each command is wrapped so that its result is printed between two sentinel lines and
    [eval] reads up to the closing one. The banner system-console prints at startup. *)

type t

(** Starts system-console in text mode ([-cli -disable_readline]) and waits until it
    answers a first command.

    [on_output] receives each line system-console prints outside a reply such as the
    startup banner. Defaults to discarding them. *)
val start : ?on_output:(string -> unit) -> Toolchain.t -> t Or_error.t

(** Runs one TCL command and returns its result. A TCL error becomes an [Error] holding
    its message. [command] must be a complete brace-balanced TCL command.

    Blocks until system-console replies. system-console applies its own timeout to each
    hardware access, so a board that stops responding gives a TCL error and does not block
    forever. *)
val eval : t -> string -> string Or_error.t

(** Ends the process. Later calls to [eval] return an error. Calling it twice is fine. *)
val close : t -> unit

(** {1 TCL values} *)

(** Splits a TCL list (since system-console returns one) into its items. An item containing
    spaces is braced in the list and the braces are removed. Nested lists are not
    split. *)
val parse_list : string -> string list

(** Braces [s] so TCL reads it as one word, e.g., a service path containing spaces. *)
val brace : string -> string

(** {1 The protocol, exposed so it can be tested} *)

(** The line [eval] writes for [command] (newline included). *)
val wrap : string -> string

(** Reads one reply with [next_line], which returns [None] at end of input. Lines before
    the opening sentinel go to [on_other_line]. Returns an [Error] for a TCL error or
    when input ends before the closing sentinel. *)
val read_reply
  :  next_line:(unit -> string option)
  -> on_other_line:(string -> unit)
  -> string Or_error.t
