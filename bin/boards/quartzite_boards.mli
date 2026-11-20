(** The boards quartzite supports, one entry per board.

    The command line takes its board list from here, and so does [target_ml.exe], which
    writes the [target.ml] of an example in [examples/common/]. Adding a board here makes it
    a value for [-board] and for an example's [BOARD=]. The library links every board's
    library, so a program that depends on it can name any board's modules. *)

val all : Quartzite_cli.Board_entry.t list
