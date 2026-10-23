open! Core

type t =
  { pins : Pin.t list
  ; ignored : (string * int) list
  }
[@@deriving sexp_of]

(* Quoted string is one token so e.g., "3.3-V LVTTL" stays as a single token. *)
let tokens line =
  String.split line ~on:'"'
  |> List.concat_mapi ~f:(fun i segment ->
    if i % 2 = 1
    then [ segment ]
    else
      String.split_on_chars segment ~on:[ ' '; '\t'; '\r' ]
      |> List.filter ~f:(Fn.non String.is_empty))
;;

(* Intel reference files use upper case but Hardcaml emits lower case. Quartus pin names are
   case-insensitive. *)
let port_and_index name =
  let name = String.lowercase name in
  match String.lsplit2 name ~on:'[' with
  | Some (port, rest) ->
    (match Option.bind (String.chop_suffix rest ~suffix:"]") ~f:Int.of_string_opt with
     | Some index -> port, Some index
     | None -> name, None)
  | None -> name, None
;;

let parse lines =
  let locations = Hashtbl.Poly.create () in
  let io_standards = Hashtbl.Poly.create () in
  let ignored = Hashtbl.create (module String) in
  List.iter lines ~f:(fun line ->
    match tokens line with
    | [] -> ()
    | first :: _ when String.is_prefix first ~prefix:"#" -> ()
    | [ "set_location_assignment"; location; "-to"; name ] ->
      Hashtbl.set locations ~key:(port_and_index name) ~data:location
    | [ "set_instance_assignment"; "-name"; "IO_STANDARD"; value; "-to"; name ] ->
      Hashtbl.set
        io_standards
        ~key:(port_and_index name)
        ~data:(Io_standard.of_qsf_string value)
    | first :: _ -> Hashtbl.incr ignored first);
  let open Or_error.Let_syntax in
  let%map pins =
    Hashtbl.to_alist locations
    |> List.sort ~compare:[%compare: (string * int option) * string]
    |> List.map ~f:(fun ((port, index), location) ->
      let pin io_standard =
        { Pin.port
        ; index
        ; location
        ; io_standard
        ; current_strength = None
        ; slew_rate = None
        }
      in
      match Hashtbl.find io_standards (port, index) with
      | Some io_standard -> Ok (pin io_standard)
      | None ->
        Or_error.error_s
          [%message
            "The .qsf assigns a location but no IO_STANDARD"
              ~pin:(Pin.name (pin (Other "")))
              ~hint:
                "add a set_instance_assignment -name IO_STANDARD line for it. Quartus \
                 defaults an unassigned pin to 2.5 V"])
    |> Or_error.combine_errors
  in
  { pins
  ; ignored = Hashtbl.to_alist ignored |> List.sort ~compare:[%compare: string * int]
  }
;;

let load file =
  Or_error.try_with (fun () -> In_channel.read_lines file)
  |> Or_error.bind ~f:parse
  |> Or_error.tag_s ~tag:[%message "Cannot read the pin assignments" ~file]
;;

module Difference = struct
  module Assignment = struct
    type t =
      { location : string
      ; io_standard : Io_standard.t
      }
    [@@deriving sexp_of, equal]

    let of_pin (pin : Pin.t) = { location = pin.location; io_standard = pin.io_standard }
  end

  type t =
    | Assigned_more_than_once of string
    | Not_in_reference of string
    | Missing_from_board of string
    | Disagrees of
        { pin : string
        ; board : Assignment.t
        ; reference : Assignment.t
        }
  [@@deriving sexp_of]
end

let by_name pins =
  List.map pins ~f:(fun pin -> Pin.name pin, Difference.Assignment.of_pin pin)
  |> Map.of_alist_reduce (module String) ~f:(fun _ last -> last)
;;

let diff ?(reference_first_index = []) t pins =
  let pins =
    List.map pins ~f:(fun (pin : Pin.t) ->
      match List.Assoc.find reference_first_index pin.port ~equal:String.equal with
      | Some first -> { pin with index = Option.map pin.index ~f:(( + ) first) }
      | None -> pin)
  in
  let duplicates =
    List.map pins ~f:Pin.name
    |> List.find_all_dups ~compare:String.compare
    |> List.map ~f:(fun name -> Difference.Assigned_more_than_once name)
  in
  let differences =
    Map.fold2 (by_name pins) (by_name t.pins) ~init:[] ~f:(fun ~key ~data acc ->
      match data with
      | `Left _ -> Difference.Not_in_reference key :: acc
      | `Right _ -> Missing_from_board key :: acc
      | `Both (board, reference) ->
        if Difference.Assignment.equal board reference
        then acc
        else Disagrees { pin = key; board; reference } :: acc)
  in
  duplicates @ List.rev differences
;;
