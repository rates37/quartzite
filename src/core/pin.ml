(* pin.ml *)
open! Base

module Current_strength = struct
  type t =
    | Ma_2
    | Ma_4
    | Ma_8
    | Ma_12
    | Ma_16
  [@@deriving sexp_of, compare, equal, enumerate]

  let to_qsf_string = function
    | Ma_2 -> "2MA"
    | Ma_4 -> "4MA"
    | Ma_8 -> "8MA"
    | Ma_12 -> "12MA"
    | Ma_16 -> "16MA"
  ;;
end

type t =
  { port : string
  ; index : int option
  ; location : string
  ; io_standard : Io_standard.t
  ; current_strength : Current_strength.t option
  ; slew_rate : int option
  }
[@@deriving sexp_of, compare, equal]

let name t =
  match t.index with
  | None -> t.port
  | Some index -> Printf.sprintf "%s[%d]" t.port index
;;

let normalise_location location =
  let location = String.uppercase (String.strip location) in
  Option.value (String.chop_prefix location ~prefix:"PIN_") ~default:location
;;

let port_pattern t =
  match t.index with
  | None -> t.port
  | Some _ -> t.port ^ "[*]"
;;

let port_patterns ts =
  let seen = Hash_set.create (module String) in
  List.filter_map ts ~f:(fun t ->
    let pattern = port_pattern t in
    if Hash_set.mem seen pattern
    then None
    else (
      Hash_set.add seen pattern;
      Some pattern))
;;

let scalar ~port ~io_standard ?current_strength ?slew_rate location =
  { port; index = None; location; io_standard; current_strength; slew_rate }
;;

let bus ~port ~io_standard ?current_strength ?slew_rate ?(first_index = 0) locations =
  List.mapi locations ~f:(fun i location ->
    { port
    ; index = Some (first_index + i)
    ; location
    ; io_standard
    ; current_strength
    ; slew_rate
    })
;;

let to_qsf_lines t =
  let name = name t in
  let instance assignment value =
    Printf.sprintf "set_instance_assignment -name %s %s -to %s" assignment value name
  in
  List.concat
    [ [ Printf.sprintf "set_location_assignment %s -to %s" t.location name
      ; instance
          "IO_STANDARD"
          (Printf.sprintf "%S" (Io_standard.to_qsf_string t.io_standard))
      ]
    ; (match t.current_strength with
       | None -> []
       | Some current_strength ->
         [ instance
             "CURRENT_STRENGTH_NEW"
             (Printf.sprintf "%S" (Current_strength.to_qsf_string current_strength))
         ])
    ; (match t.slew_rate with
       | None -> []
       | Some slew_rate -> [ instance "SLEW_RATE" (Int.to_string slew_rate) ])
    ]
;;
