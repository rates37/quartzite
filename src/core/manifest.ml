(* manifest.ml *)
open! Core

module Status = struct
  type t =
    | Unchanged
    | Modified
    | Missing
  [@@deriving sexp_of, equal]
end

type entry =
  { file : string
  ; digest : string
  }

type t = entry list

let file_name = "quartzite-manifest.txt"

let digest path =
  match Md5.digest_file_blocking path with
  | digest -> Some (Md5.to_hex digest)
  | exception _ -> None
;;

let header =
  [ "# The files quartzite generated in this directory, with an MD5 of each as it was"
  ; "# written. [quartzite clean -all] deletes the ones that still match and leaves"
  ; "# anything else here alone."
  ]
;;

let write ~dir ~files =
  let lines =
    List.filter_map files ~f:(fun file ->
      Option.map (digest (dir ^/ file)) ~f:(fun digest -> sprintf "%s  %s" digest file))
  in
  Out_channel.write_lines (dir ^/ file_name) (header @ lines)
;;

let load ~dir =
  let open Or_error.Let_syntax in
  let path = dir ^/ file_name in
  let%bind lines =
    Or_error.try_with (fun () -> In_channel.read_lines path)
    |> Or_error.tag_s
         ~tag:
           [%message
             "No quartzite manifest in this directory"
               ~expected:(path : string)
               ~hint:
                 "one is written when the project is emitted, so a directory from an \
                  earlier version of quartzite has none"]
  in
  List.filter_map lines ~f:(fun line ->
    let line = String.strip line in
    if String.is_empty line || String.is_prefix line ~prefix:"#"
    then None
    else (
      match String.lsplit2 line ~on:' ' with
      | Some (digest, file) -> Some (Ok { digest; file = String.strip file })
      | None ->
        Some
          (Or_error.error_s
             [%message "Cannot parse a line of the manifest" ~file:(path : string) ~line])))
  |> Or_error.combine_errors
;;

let entries t ~dir =
  List.map t ~f:(fun entry ->
    ( entry.file
    , match digest (dir ^/ entry.file) with
      | None -> Status.Missing
      | Some digest ->
        if String.equal digest entry.digest then Unchanged else Status.Modified ))
;;
