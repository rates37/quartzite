(* build_inputs.ml *)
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

type t =
  { assignments : (string * string) list
  ; instance_assignments : Instance_assignment.t list
  ; sdc_constraints : Sdc.t list
  ; files : (string * string) list
  ; top_level_entity : string option
  }
[@@deriving sexp_of, equal]

let empty =
  { assignments = []
  ; instance_assignments = []
  ; sdc_constraints = []
  ; files = []
  ; top_level_entity = None
  }
;;

(* Order is contribution order and a repeat of something already there gets dropped. Two
   instances of the same IP contribute the same timing constraint, and the .sdc needs one
   copy of it.

   Quadratic in the length of the result, since each value is searched for in what has been
   kept and then appended. A design contributes a handful of assignments and constraints,
   so the lists are tens of entries at most. A design that made these long enough to
   matter would want a set keyed on the assignment name. *)
let append_new existing added ~equal =
  List.fold added ~init:existing ~f:(fun kept value ->
    if List.mem kept value ~equal then kept else kept @ [ value ])
;;

(* Quartus reads a .qsf top to bottom and keeps the last value it sees for an assignment
   that names a setting, so one name carrying two values means one of them never 
   actually reaches the fitter. A few names are lists instead: a project has as many
   source files as it has source files, and each one is its own line. *)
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
          "Quartus keeps the last value, so one of these never reaches the fitter; set \
           it in one place"]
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
                  "Quartus keeps the last value, so one of these never reaches the \
                   fitter; set it in one place"]
        | None -> kept @ [ assignment ]))
;;

let combine left right =
  let files =
    List.fold right.files ~init:left.files ~f:(fun files (name, contents) ->
      match List.Assoc.find files name ~equal:String.equal with
      | Some existing when String.equal existing contents -> files
      | Some _ ->
        raise_s
          [%message
            "Two contributors generate different files under the same name"
              ~file:(name : string)
              ~hint:"give one of them a different name"]
      | None -> files @ [ name, contents ])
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
            ~hint:"only one thing can own the top level; drop one of them"]
  in
  { assignments = append_assignments left.assignments right.assignments
  ; instance_assignments =
      append_instance_assignments left.instance_assignments right.instance_assignments
  ; sdc_constraints =
      append_new left.sdc_constraints right.sdc_constraints ~equal:Sdc.equal
  ; files
  ; top_level_entity
  }
;;

let concat inputs = List.fold inputs ~init:empty ~f:combine
let global_assignment ~name ~value = { empty with assignments = [ name, value ] }
let verilog_file file = global_assignment ~name:"VERILOG_FILE" ~value:file
let qip_file file = global_assignment ~name:"QIP_FILE" ~value:file
let mif_file file = global_assignment ~name:"MIF_FILE" ~value:file
let seed seed = global_assignment ~name:"SEED" ~value:(Int.to_string seed)

let instance_assignment ~name ~value ~to_ =
  { empty with instance_assignments = [ { Instance_assignment.name; value; to_ } ] }
;;

let virtual_pin to_ = instance_assignment ~name:"VIRTUAL_PIN" ~value:"ON" ~to_
let sdc constraints = { empty with sdc_constraints = constraints }
let top_level_entity entity = { empty with top_level_entity = Some entity }
let generated_file ~name ~contents = { empty with files = [ name, contents ] }
let qsf_line ~name ~value = Printf.sprintf "set_global_assignment -name %s %s" name value
let assignments t = t.assignments
let instance_assignments t = t.instance_assignments
let sdc_constraints t = t.sdc_constraints
let files_to_write t = t.files
let top_level_entity_override t = t.top_level_entity

(* A stack rather than one accumulator so that a nested [collect] takes its own
   contributions and nothing else. Contributions made outside any [collect] land nowhere,
   which is the case where nothing is being generated: a simulation elaborates the same
   design and has no project to put anything in. *)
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
