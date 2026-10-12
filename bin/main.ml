open Quartzite_cli

(* The boards the command line can name. The rest of quartzite is functors over one board
   and never lists them, but [boards], [pins], [init] and [flash] need the list. *)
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
