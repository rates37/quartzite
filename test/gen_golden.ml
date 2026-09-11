(* gen_golden.ml *)

(* Prints the constraint files a board generates, so dune can diff them against the
   committed goldens. After an intentional change, run [dune promote] to update them. *)

open! Core
module Constraints = Quartzite.Constraints.Make (Quartzite_de10_lite.De10_lite)

let () =
  match (Sys.get_argv ()).(1) with
  | "qsf" -> print_string (Constraints.qsf ~project:"de10_lite" ~top:"top" ())
  | "sdc" -> print_string (Constraints.sdc ())
  | "qpf" -> print_string (Constraints.qpf ~project:"de10_lite" ~quartus_version:"18.1")
  | other -> raise_s [%message "unknown file kind" ~_:(other : string)]
;;
