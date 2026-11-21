(* Prints the target.ml of an example built for one board:

     target_ml.exe de2_115

   writes [module Board = Quartzite_de2_115.De2_115] on stdout. The argument is a board id
   as [quartzite boards] prints it. An unknown id prints the list of ids and exits 1.

   [Board] is an alias, not an [include], so a type the example's design derives from it
   equals the one the board's own library derives, e.g., for [Board_sim.Make]. *)

open! Core
open Quartzite_cli

let () =
  match Sys.get_argv () with
  | [| _; id |] ->
    (match Board_entry.find Quartzite_boards.all id with
     | Ok entry ->
       printf "(* Generated for BOARD=%s. *)\nmodule Board = %s\n" id entry.module_path
     | Error error ->
       eprint_s [%sexp (error : Error.t)];
       exit 1)
  | _ ->
    eprintf "usage: target_ml.exe BOARD\n";
    exit 2
;;
