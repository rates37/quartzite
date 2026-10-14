open! Core

(** The output of [quartzite boards] and [quartzite pins]. All of it comes from the board
    module, so it matches the constraints a build generates. *)

(** Formats the board's id and name, device and family, fixed-peripheral counts, clocks,
    other peripherals, the configuration image [flash] builds, and the library and module a
    design names. *)
val summary : Board_entry.t -> string

(** Formats every pin the generated .qsf assigns, grouped as the .qsf groups them: port,
    location, I/O standard, and I/O bank where the device module has a bank map. *)
val pin_table : Board_entry.t -> string
