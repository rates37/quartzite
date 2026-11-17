open! Base

module Instance_assignment = struct
  type t =
    { name : string
    ; value : string
    ; to_ : string
    }
  [@@deriving sexp_of, equal]

  let to_qsf_line { name; value; to_ } =
    Printf.sprintf "set_instance_assignment -name %s %s -to %s" name value to_
  ;;
end

(* Where a file that has to exist in the project directory comes from. A generated one
   stores the file contents. A copied one stores the path to read them from when the
   emitting program runs. Both end up as a file beside the .qsf in the project dir. *)
module File_origin = struct
  type t =
    | Generated of string
    | Copied_from of string
  [@@deriving sexp_of, equal]

  let describe = function
    | Generated _ -> "generated contents"
    | Copied_from path -> "a copy of " ^ path
  ;;
end

module Block_ram_use = struct
  type t =
    { name : string
    ; width : int
    ; depth : int
    ; blocks : int
    }
  [@@deriving sexp_of, equal]
end

type t =
  { assignments : (string * string) list
  ; instance_assignments : Instance_assignment.t list
  ; sdc_constraints : Sdc.t list
  ; files : (string * File_origin.t) list
  ; top_level_entity : string option
  ; pins_left_off : string list
  ; wrapper_instances : Wrapper_instance.t list
  ; block_ram_uses : Block_ram_use.t list
  }
[@@deriving sexp_of, equal]

let empty =
  { assignments = []
  ; instance_assignments = []
  ; sdc_constraints = []
  ; files = []
  ; top_level_entity = None
  ; pins_left_off = []
  ; wrapper_instances = []
  ; block_ram_uses = []
  }
;;

(* Keeps contribution order and drops a repeat of something already there. Two instances
   of one IP contribute the same timing constraint so the .sdc only needs one copy.

   Runs quadratic in the length of the result, since each value is searched for in what
   has been kept and then appended. A design typically contributes tens of entries at
   most. *)
let append_new existing added ~equal =
  List.fold added ~init:existing ~f:(fun kept value ->
    if List.mem kept value ~equal then kept else kept @ [ value ])
;;

(* Quartus reads a .qsf top to bottom and keeps the last value it reads for an assignment
   that names a setting. So one name with two values leaves the earlier one out of the
   build.

   Each name below holds a list. A compile given two of each read both files, and Quartus
   kept both lines when it wrote the .qsf back. TOP_LEVEL_ENTITY given twice kept only the
   last. *)
let repeatable_assignments =
  [ "VERILOG_FILE"
  ; "SYSTEMVERILOG_FILE"
  ; "VHDL_FILE"
  ; "SOURCE_FILE"
  ; "QIP_FILE"
  ; "QSYS_FILE"
  ; "MIF_FILE"
  ; "HEX_FILE"
  ; "SDC_FILE"
  ; "SEARCH_PATH"
  ]
;;

let assignment_is_repeatable name =
  List.mem repeatable_assignments (String.uppercase name) ~equal:String.equal
;;

let conflicting_assignment ~name ~first ~second =
  raise_s
    [%message
      "Two contributors set one global assignment to different values"
        ~assignment:(name : string)
        (first : string)
        (second : string)
        ~hint:
          "Quartus keeps the last value it reads, so one of these would not reach the \
           fitter; set it in one place"]
;;

let append_assignments existing added =
  List.fold added ~init:existing ~f:(fun kept ((name, value) as assignment) ->
    if List.mem kept assignment ~equal:[%equal: string * string]
    then kept
    else (
      match List.Assoc.find kept name ~equal:String.equal with
      | Some first when not (assignment_is_repeatable name) ->
        conflicting_assignment ~name ~first ~second:value
      | Some _ | None -> kept @ [ assignment ]))
;;

let append_instance_assignments existing added =
  List.fold
    added
    ~init:existing
    ~f:(fun kept ({ Instance_assignment.name; value; to_ } as assignment) ->
      if List.mem kept assignment ~equal:Instance_assignment.equal
      then kept
      else (
        match
          List.find kept ~f:(fun kept ->
            String.equal kept.name name && String.equal kept.to_ to_)
        with
        | Some first ->
          raise_s
            [%message
              "Two contributors set one instance assignment to different values"
                ~assignment:(name : string)
                ~(to_ : string)
                ~first:(first.value : string)
                ~second:(value : string)
                ~hint:
                  "Quartus keeps the last value it reads, so one of these would not \
                   reach the fitter; set it in one place"]
        | None -> kept @ [ assignment ]))
;;

let conflicting_file ~name ~first ~second =
  match (first : File_origin.t), (second : File_origin.t) with
  | Generated _, Generated _ ->
    raise_s
      [%message
        "Two contributors generate different files under the same name"
          ~file:(name : string)
          ~hint:"give one of them a different name"]
  | _ ->
    raise_s
      [%message
        "Two contributors put different files under one name in the project"
          ~file:(name : string)
          ~first:(File_origin.describe first : string)
          ~second:(File_origin.describe second : string)
          ~hint:"give one of them a different name"]
;;

let combine left right =
  let files =
    List.fold right.files ~init:left.files ~f:(fun files (name, origin) ->
      match List.Assoc.find files name ~equal:String.equal with
      | Some existing when File_origin.equal existing origin -> files
      | Some existing -> conflicting_file ~name ~first:existing ~second:origin
      | None -> files @ [ name, origin ])
  in
  let top_level_entity =
    match left.top_level_entity, right.top_level_entity with
    | None, entity | entity, None -> entity
    | Some left, Some right when String.equal left right -> Some left
    | Some left, Some right ->
      raise_s
        [%message
          "Two contributors each set the top-level entity"
            (left : string)
            (right : string)
            ~hint:"a project has one top level; drop one of them"]
  in
  { assignments = append_assignments left.assignments right.assignments
  ; instance_assignments =
      append_instance_assignments left.instance_assignments right.instance_assignments
  ; sdc_constraints =
      append_new left.sdc_constraints right.sdc_constraints ~equal:Sdc.equal
  ; files
  ; top_level_entity
  ; pins_left_off = append_new left.pins_left_off right.pins_left_off ~equal:String.equal
  ; wrapper_instances =
      (let instances =
         append_new
           left.wrapper_instances
           right.wrapper_instances
           ~equal:Wrapper_instance.equal
       in
       (match
          List.find_a_dup instances ~compare:(fun (a : Wrapper_instance.t) b ->
            String.compare a.instance_name b.instance_name)
        with
        | Some instance ->
          raise_s
            [%message
              "Two different wrapper instances share a name"
                ~instance:(instance.instance_name : string)]
        | None -> ());
       instances)
  ;
    block_ram_uses = left.block_ram_uses @ right.block_ram_uses
  }
;;

let concat inputs = List.fold inputs ~init:empty ~f:combine
let global_assignment ~name ~value = { empty with assignments = [ name, value ] }
let verilog_file file = global_assignment ~name:"VERILOG_FILE" ~value:file
let qip_file file = global_assignment ~name:"QIP_FILE" ~value:file
let mif_file file = global_assignment ~name:"MIF_FILE" ~value:file
let seed seed = global_assignment ~name:"SEED" ~value:(Int.to_string seed)
let search_path directory = global_assignment ~name:"SEARCH_PATH" ~value:directory

let assignment_name_for_extension =
  [ ".v", "VERILOG_FILE"
  ; ".sv", "SYSTEMVERILOG_FILE"
  ; ".vhd", "VHDL_FILE"
  ; ".vhdl", "VHDL_FILE"
  ; ".qip", "QIP_FILE"
  ; ".qsys", "QSYS_FILE"
  ; ".mif", "MIF_FILE"
  ; ".hex", "HEX_FILE"
  ; ".sdc", "SDC_FILE"
  ]
;;

let source_file file =
  let extension = String.lowercase (Stdlib.Filename.extension file) in
  match List.Assoc.find assignment_name_for_extension extension ~equal:String.equal with
  | Some name -> global_assignment ~name ~value:file
  | None ->
    raise_s
      [%message
        "No .qsf assignment is known for this file extension"
          ~(file : string)
          ~known:(List.map assignment_name_for_extension ~f:fst : string list)
          ~hint:
            "name the assignment yourself with [global_assignment], or rename the file"]
;;

let file_to_copy ?name path =
  let name = Option.value name ~default:(Stdlib.Filename.basename path) in
  { empty with files = [ name, File_origin.Copied_from path ] }
;;

let instance_assignment ~name ~value ~to_ =
  { empty with instance_assignments = [ { Instance_assignment.name; value; to_ } ] }
;;

let virtual_pin to_ = instance_assignment ~name:"VIRTUAL_PIN" ~value:"ON" ~to_
let sdc constraints = { empty with sdc_constraints = constraints }
let top_level_entity entity = { empty with top_level_entity = Some entity }

let generated_file ~name ~contents =
  { empty with files = [ name, File_origin.Generated contents ] }
;;

let qsf_line ~name ~value = Printf.sprintf "set_global_assignment -name %s %s" name value
let assignments t = t.assignments

(* The components of an absolute path, with "." dropped and ".." applied. *)
let path_components path =
  String.split path ~on:'/'
  |> List.fold ~init:[] ~f:(fun reversed component ->
    match component, reversed with
    | ("" | "."), _ -> reversed
    | "..", _ :: rest -> rest
    | "..", [] -> []
    | component, _ -> component :: reversed)
  |> List.rev
;;

(* The Windows drive of a WSL path such as /mnt/c/..., if it has one. *)
let wsl_drive = function
  | "mnt" :: drive :: _ when String.length drive = 1 -> Some drive
  | _ -> None
;;

let relative_path ~from ~to_ =
  let from = path_components from in
  let target = path_components to_ in
  (match wsl_drive from, wsl_drive target with
   | Some project_drive, Some directory_drive
     when not (String.equal project_drive directory_drive) ->
     raise_s
       [%message
         "A SEARCH_PATH directory is on a different drive from the project"
           ~directory:(to_ : string)
           ~project_directory:(String.concat ~sep:"/" ("" :: from) : string)
           ~hint:
             "the path is written relative to the project, and no relative path crosses \
              drives; copy the files in with [Source.copy_only] or move the project"]
   | _ -> ());
  let rec drop_common from target =
    match from, target with
    | a :: from, b :: target when String.equal a b -> drop_common from target
    | _ -> from, target
  in
  let up, down = drop_common from target in
  match List.map up ~f:(fun _ -> "..") @ down with
  | [] -> "."
  | components -> String.concat ~sep:"/" components
;;

let relative_search_paths t ~project_directory =
  { t with
    assignments =
      List.map t.assignments ~f:(fun ((name, value) as assignment) ->
        if String.equal name "SEARCH_PATH" && String.is_prefix value ~prefix:"/"
        then name, relative_path ~from:project_directory ~to_:value
        else assignment)
  }
;;

let instance_assignments t = t.instance_assignments
let sdc_constraints t = t.sdc_constraints

let files_to_write t =
  List.filter_map t.files ~f:(function
    | name, File_origin.Generated contents -> Some (name, contents)
    | _, Copied_from _ -> None)
;;

let files_to_copy t =
  List.filter_map t.files ~f:(function
    | name, File_origin.Copied_from path -> Some (name, path)
    | _, Generated _ -> None)
;;

let top_level_entity_override t = t.top_level_entity
let leave_pins_off pins = { empty with pins_left_off = pins }
let pins_left_off t = t.pins_left_off
let wrapper_instance instance = { empty with wrapper_instances = [ instance ] }
let wrapper_instances t = t.wrapper_instances

let block_ram_use ~name ~width ~depth ~blocks =
  { empty with block_ram_uses = [ { Block_ram_use.name; width; depth; blocks } ] }
;;

let block_ram_uses t = t.block_ram_uses

let block_ram_blocks_used t =
  List.sum (module Int) t.block_ram_uses ~f:(fun use -> use.blocks)
;;

(* A stack instead of one accumulator, so a nested [collect] takes its own contributions and
   nothing else. *)
let collecting : t ref list ref = ref []

let contribute inputs =
  match !collecting with
  | [] -> ()
  | current :: _ -> current := combine !current inputs
;;

let collect f =
  let current = ref empty in
  collecting := current :: !collecting;
  let result =
    Exn.protect ~f ~finally:(fun () -> collecting := List.tl_exn !collecting)
  in
  result, !current
;;
