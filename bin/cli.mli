open! Core

(** The quartzite command line. Every command that fails prints the error and exits 1.

    [boards] is the list of boards the commands can name. The executable supplies it, so a
    new board is added in one place. *)
val command : Board_entry.t list -> Command.t
