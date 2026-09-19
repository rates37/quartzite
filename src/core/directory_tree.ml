(* directory_tree.ml *)
open! Core

(* [Stdlib.Sys.is_directory] follows a symlink and raises when the process cannot stat the
   path. Both matter here: a symlink to a directory is unlinked rather than descended into,
   and an entry that cannot be read is not one to recurse through. *)
let is_real_directory path =
  match Core_unix.lstat path with
  | { st_kind = S_DIR; _ } -> true
  | _ -> false
  | exception _ -> false
;;

let exists path =
  try Stdlib.Sys.file_exists path with
  | _ -> false
;;

let rec remove path =
  if is_real_directory path
  then (
    Array.iter (Stdlib.Sys.readdir path) ~f:(fun entry -> remove (path ^/ entry));
    Core_unix.rmdir path)
  else if exists path
  then Stdlib.Sys.remove path
;;

let rec copy ~src ~dst ~skip =
  let entries = Stdlib.Sys.readdir src in
  Core_unix.mkdir_p dst;
  Array.iter entries ~f:(fun entry ->
    let from = src ^/ entry in
    if not (List.mem skip entry ~equal:String.equal)
    then
      if is_real_directory from
      then copy ~src:from ~dst:(dst ^/ entry) ~skip:[]
      else Out_channel.write_all (dst ^/ entry) ~data:(In_channel.read_all from))
;;
