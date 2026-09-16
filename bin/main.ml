(* main.ml *)

(* The boards the command line knows about. Everything else in quartzite is a functor over
   one board and never lists them, but [boards], [pins], [init] and [flash] have to. The
   list lives here instead of in the library, so adding a board changes no file shared with
   other boards apart from this one line. *)

open Quartzite_cli

let boards : Board_entry.t list =
  [ { id = "de10_lite"
    ; library = "quartzite.de10_lite"
    ; module_path = "Quartzite_de10_lite.De10_lite"
    ; board = (module Quartzite_de10_lite.De10_lite)
    }
  ; { id = "de2_115"
    ; library = "quartzite.de2_115"
    ; module_path = "Quartzite_de2_115.De2_115"
    ; board = (module Quartzite_de2_115.De2_115)
    }
  ]
;;

let () = Command_unix.run (Cli.command boards)
