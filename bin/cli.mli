(* cli.mli *)
open! Core

(** The quartzite command line: [init], [check], [compile], [program], [flash], [cables],
    [report], [sweep], [simulate], [boards], [pins], [import-qsf] and [doctor]. Every command that
    reports a failure prints the error and exits 1.

    [boards] is every board the commands can name. The executable supplies it, so the list
    is the one place a new board has to be added. *)
val command : Board_entry.t list -> Command.t
