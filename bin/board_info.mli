(* board_info.mli *)
open! Core

(** What [quartzite boards] and [quartzite pins] print. Everything comes out of the board
    module, so the text cannot disagree with the constraints a build generates. *)

(** The board's id and name, device and family, the counts of the fixed peripherals, its
    clocks, its other peripherals, the configuration image [flash] builds, and the library
    and module a design names. *)
val summary : Board_entry.t -> string

(** Every pin the generated .qsf assigns, grouped as the .qsf groups them: port, location,
    I/O standard, and I/O bank where the device module has a bank map. *)
val pin_table : Board_entry.t -> string
