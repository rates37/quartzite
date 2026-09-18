(* skeleton.ml *)
open! Core

(* Library names a project links or generates, which a design library cannot also take. *)
let reserved_names =
  [ "main"; "test"; "base"; "core"; "stdio"; "hardcaml"; "ppx_jane"; "ppx_hardcaml" ]
;;

let check_project_name name =
  let valid_start = (not (String.is_empty name)) && Char.is_lowercase name.[0] in
  let valid_rest =
    String.for_all name ~f:(fun c ->
      Char.is_lowercase c || Char.is_digit c || Char.equal c '_')
  in
  if not (valid_start && valid_rest)
  then
    Or_error.error_s
      [%message
        "A project name has to be a lowercase OCaml module name"
          ~_:(name : string)
          ~expected:"a lowercase letter, then lowercase letters, digits and underscores"
          ~hint:"pass -project NAME"]
  else if
    List.mem reserved_names name ~equal:String.equal
    || String.is_prefix name ~prefix:"quartzite"
  then
    Or_error.error_s
      [%message
        "That project name collides with a library the project uses"
          ~_:(name : string)
          ~hint:"pass -project NAME"]
  else Ok ()
;;

let project_name_of_directory directory =
  let name =
    String.rstrip directory ~drop:(Char.equal '/')
    |> Filename.basename
    (* The rule that gives a board its [sanitised_name] applied to a directory name. *)
    |> Quartzite.Board.sanitise_name
  in
  Or_error.map (check_project_name name) ~f:(fun () -> name)
;;

let files (entry : Board_entry.t) ~project =
  let module B = (val entry.board) in
  let substitutions =
    [ "{{project}}", project
    ; "{{Project}}", String.capitalize project
    ; "{{board_name}}", B.name
    ; "{{board_id}}", entry.id
    ; "{{board_library}}", entry.library
    ; "{{board_module}}", entry.module_path
    ]
  in
  let fill ~path template =
    let contents =
      List.fold substitutions ~init:template ~f:(fun text (pattern, with_) ->
        String.substr_replace_all text ~pattern ~with_)
    in
    if String.is_substring contents ~substring:"{{"
    then
      raise_s
        [%message
          "A template has a placeholder nothing fills in"
            ~file:(path : string)
            ~known:(List.map substitutions ~f:fst : string list)];
    path, contents
  in
  List.map
    [ "dune-project", Templates.dune_project
    ; "dune", Templates.dune
    ; project ^ ".ml", Templates.design_ml
    ; "main.ml", Templates.main_ml
    ; "test/dune", Templates.test_dune
    ; "test/test_" ^ project ^ ".ml", Templates.test_design_ml
    ; "quartus/dune", Templates.quartus_dune
    ; ".gitignore", Templates.gitignore
    ; "README.md", Templates.readme
    ]
    ~f:(fun (path, template) -> fill ~path template)
;;

let write ~dir files =
  let non_empty =
    match Stdlib.Sys.readdir dir with
    | entries -> Array.length entries > 0
    | exception _ -> false
  in
  if non_empty
  then
    Or_error.error_s
      [%message
        "The directory already has files in it"
          ~_:(dir : string)
          ~hint:"init writes a new project; give it a directory that is empty or absent"]
  else
    Or_error.try_with (fun () ->
      List.iter files ~f:(fun (path, contents) ->
        let path = dir ^/ path in
        Core_unix.mkdir_p (Filename.dirname path);
        Out_channel.write_all path ~data:contents))
;;
