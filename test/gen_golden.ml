(* gen_golden.ml *)

(* Prints the constraint files a board generates, so dune can diff them against the
   committed goldens. After an intentional change, run [dune promote] to update them.

     gen_golden.exe BOARD KIND    e.g. gen_golden.exe de2_115 sdc *)

open! Core

let () =
  let argv = Sys.get_argv () in
  let board = argv.(1) in
  let (module B : Quartzite.Board_intf.S) =
    match board with
    | "de10_lite" -> (module Quartzite_de10_lite.De10_lite)
    | "de2_115" -> (module Quartzite_de2_115.De2_115)
    | other -> raise_s [%message "unknown board" ~_:(other : string)]
  in
  let module Constraints = Quartzite.Constraints.Make (B) in
  match argv.(2) with
  | "qsf" -> print_string (Constraints.qsf ~project:board ~top:"top" ())
  | "sdc" -> print_string (Constraints.sdc ())
  | "qpf" -> print_string (Constraints.qpf ~project:board ~quartus_version:"18.1")
  | other -> raise_s [%message "unknown file kind" ~_:(other : string)]
;;
