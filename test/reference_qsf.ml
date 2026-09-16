(* reference_qsf.ml *)

(* Compares a board's pin table against a vendor reference .qsf.

   Written over [Board_intf.S] rather than against one board, so any board added later
   gets the same check without extra work. *)

open! Core
open Quartzite

module Assignment = struct
  type t =
    { location : string
    ; io_standard : Io_standard.t
    }
  [@@deriving sexp_of, equal]
end

(* Intel's reference files write port names in upper case and Hardcaml emits lower case,
   so the comparison ignores case. That's safe: Quartus pin names aren't case-sensitive
   either. *)
let normalise = String.lowercase

let words line =
  String.split_on_chars line ~on:[ ' '; '\t'; '\r' ]
  |> List.filter ~f:(Fn.non String.is_empty)
;;

let parse_line line =
  match String.split line ~on:'"' with
  | [ before; value; after ] when String.is_substring before ~substring:"IO_STANDARD" ->
    (match List.last (words after) with
     | Some port -> Some (`Io_standard (normalise port, Io_standard.of_qsf_string value))
     | None -> None)
  | _ ->
    (match words line with
     | [ "set_location_assignment"; location; "-to"; port ] ->
       Some (`Location (normalise port, location))
     (* A one-word standard needs no quotes. The DE2-115 reference writes LVDS this way. *)
     | [ "set_instance_assignment"; "-name"; "IO_STANDARD"; value; "-to"; port ] ->
       Some (`Io_standard (normalise port, Io_standard.of_qsf_string value))
     | _ -> None)
;;

let parse_lines lines =
  let locations = Hashtbl.create (module String) in
  let io_standards = Hashtbl.create (module String) in
  List.iter lines ~f:(fun line ->
    match parse_line line with
    | None -> ()
    | Some (`Location (port, location)) -> Hashtbl.set locations ~key:port ~data:location
    | Some (`Io_standard (port, io_standard)) ->
      Hashtbl.set io_standards ~key:port ~data:io_standard);
  Hashtbl.to_alist locations
  |> List.map ~f:(fun (pin, location) ->
    match Hashtbl.find io_standards pin with
    | Some io_standard -> pin, { Assignment.location; io_standard }
    | None -> raise_s [%message "Reference assigns a location but no IO_STANDARD" ~pin])
  |> Map.of_alist_exn (module String)
;;

let parse_file path = parse_lines (In_channel.read_lines path)

let of_pins pins =
  List.map pins ~f:(fun (pin : Pin.t) ->
    ( normalise (Pin.name pin)
    , { Assignment.location = pin.location; io_standard = pin.io_standard } ))
  |> Map.of_alist_reduce (module String) ~f:(fun _ last -> last)
;;

(** Prints one line per disagreement, and nothing at all if the two agree, so a passing
    expect test just has an empty block. *)
let check ?(what = "board") ?(ignore_missing_from_board = false) ~reference pins =
  let duplicates =
    List.map pins ~f:(fun pin -> normalise (Pin.name pin))
    |> List.find_all_dups ~compare:String.compare
  in
  if not (List.is_empty duplicates)
  then
    print_s [%message "Pin assigned more than once" ~what ~_:(duplicates : string list)];
  Map.iter2 (of_pins pins) (parse_file reference) ~f:(fun ~key ~data ->
    match data with
    | `Left _ -> print_s [%message "Not in the reference" ~what ~pin:key]
    | `Right _ ->
      (* A board that hasn't wired up a peripheral yet will legitimately have fewer pins
         than the reference. A port that no RTL drives doesn't need an assignment. *)
      if not ignore_missing_from_board
      then print_s [%message "Missing from the board" ~what ~pin:key]
    | `Both (ours, theirs) ->
      if not (Assignment.equal ours theirs)
      then
        print_s
          [%message
            "Disagrees with the reference"
              ~what
              ~pin:key
              ~board:(ours : Assignment.t)
              ~reference:(theirs : Assignment.t)])
;;

let check_board (module B : Board_intf.S) ~reference =
  check ~what:B.name ~reference B.Pins.all
;;

(* CI checks against the committed copy. If a Quartus install happens to be around we
   compare against the original as well, so our trimmed copy can't quietly drift away from
   the file it came from. *)
let installed_reference ~relative_path =
  [ Stdlib.Sys.getenv_opt "QUARTUS_ROOTDIR" |> Option.map ~f:(fun root -> root ^/ "..")
  ; Some "/mnt/c/intelFPGA_lite/18.1"
  ; Some "/opt/intelFPGA_lite/18.1"
  ]
  |> List.filter_opt
  |> List.find_map ~f:(fun root ->
    let path = root ^/ "University_Program" ^/ relative_path in
    Option.some_if (Stdlib.Sys.file_exists path) path)
;;
