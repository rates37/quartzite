open! Core

let version =
  match Build_info.V1.version () with
  | Some version ->
    (* An opam pin from git runs [dune subst], which takes the version from the tag. *)
    String.chop_prefix_if_exists (Build_info.V1.Version.to_string version) ~prefix:"v"
  | None -> "development"
;;

let build_info =
  let library name =
    List.find_map (Build_info.V1.Statically_linked_libraries.to_list ()) ~f:(fun lib ->
      if String.equal (Build_info.V1.Statically_linked_library.name lib) name
      then
        Option.map (Build_info.V1.Statically_linked_library.version lib) ~f:(fun v ->
          name ^ " " ^ Build_info.V1.Version.to_string v)
      else None)
  in
  String.concat
    ~sep:"\n"
    (("ocaml " ^ Stdlib.Sys.ocaml_version)
     :: List.filter_opt [ library "hardcaml"; library "core" ])
;;

let () =
  Command_unix.run ~version ~build_info (Quartzite_cli.Cli.command Quartzite_boards.all)
;;
