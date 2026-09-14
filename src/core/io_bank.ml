(* io_bank.ml *)
open! Base

let vccio_volts : Io_standard.t -> float option = function
  | Lvttl_3v3 | Lvcmos_3v3 | Schmitt_trigger_3v3 -> Some 3.3
  | Lvttl_3v0 | Lvcmos_3v0 -> Some 3.0
  | Volts_2v5 | Sstl_2_class_i -> Some 2.5
  | Volts_1v8 | Sstl_18_class_i -> Some 1.8
  | Volts_1v5 -> Some 1.5
  | Volts_1v2 -> Some 1.2
  (* The supply an LVDS pin needs depends on the family and on whether it drives or
     receives, so there is no one voltage to compare it at. *)
  | Lvds -> None
  | Other _ -> None
;;

let unknown_vccio pins =
  List.filter pins ~f:(fun (pin : Pin.t) -> Option.is_none (vccio_volts pin.io_standard))
;;

(* A .pin file writes "A8" and a .qsf writes "PIN_A8". *)
let normalise_location location =
  let location = String.uppercase (String.strip location) in
  Option.value (String.chop_prefix location ~prefix:"PIN_") ~default:location
;;

let volts_to_string volts = Printf.sprintf "%.1f V" volts
let describe (pin : Pin.t) = Printf.sprintf "%s (%s)" (Pin.name pin) pin.location

(* The bank a pin is in, or [None] where the package has no such pin. *)
let banks_of_pins ~pin_banks pins =
  let by_location =
    List.map pin_banks ~f:(fun (location, bank) -> normalise_location location, bank)
    |> Map.of_alist_reduce (module String) ~f:(fun _ last -> last)
  in
  List.map pins ~f:(fun (pin : Pin.t) ->
    pin, Map.find by_location (normalise_location pin.location))
;;

let missing_pin_lines pins =
  List.map pins ~f:(fun pin ->
    Printf.sprintf
      "%s is assigned to a location this package has no signal pin at"
      (describe pin))
;;

(* [groups] holds one entry per voltage present in the bank, largest group first, so the
   line naming the pin that is on its own comes last. *)
let conflict_lines ~bank groups =
  let line (volts, pins) =
    let head = describe (List.hd_exn pins) in
    match List.length pins - 1 with
    | 0 -> Printf.sprintf "  %s: %s" (volts_to_string volts) head
    | 1 -> Printf.sprintf "  %s: %s, and 1 other" (volts_to_string volts) head
    | others ->
      Printf.sprintf "  %s: %s, and %d others" (volts_to_string volts) head others
  in
  Printf.sprintf "I/O bank %s has pins requiring different supply voltages" bank
  :: List.map groups ~f:line
;;

(* Stable sorts, so every list stays in the order the board declared its pins and the
   pin named on a line is the first one written at that voltage. *)
let group_by ~compare ~key entries =
  List.stable_sort entries ~compare:(fun a b -> compare (key a) (key b))
  |> List.group ~break:(fun a b -> compare (key a) (key b) <> 0)
;;

let check ~pin_banks pins =
  let located = banks_of_pins ~pin_banks pins in
  let missing =
    List.filter_map located ~f:(fun (pin, bank) ->
      Option.some_if (Option.is_none bank) pin)
  in
  let conflicts =
    List.filter_map located ~f:(fun (pin, bank) ->
      let%bind.Option bank = bank in
      let%map.Option volts = vccio_volts pin.Pin.io_standard in
      bank, volts, pin)
    |> group_by ~compare:String.compare ~key:(fun (bank, _, _) -> bank)
    |> List.filter_map ~f:(fun entries ->
      let bank, _, _ = List.hd_exn entries in
      let groups =
        group_by ~compare:Float.compare ~key:(fun (_, volts, _) -> volts) entries
        |> List.map ~f:(fun group ->
          let _, volts, _ = List.hd_exn group in
          volts, List.map group ~f:(fun (_, _, pin) -> pin))
        |> List.sort ~compare:(fun (volts_a, pins_a) (volts_b, pins_b) ->
          match Int.compare (List.length pins_b) (List.length pins_a) with
          | 0 -> Float.compare volts_b volts_a
          | ordering -> ordering)
      in
      if List.length groups < 2 then None else Some (conflict_lines ~bank groups))
  in
  match
    missing_pin_lines missing :: conflicts |> List.filter ~f:(Fn.non List.is_empty)
  with
  | [] -> Ok ()
  (* One block per problem, separated by a blank line. [Error.of_list] would sexp-quote
     each block and make the whole thing one line of escapes. *)
  | blocks ->
    Error
      (Error.of_string
         (List.map blocks ~f:(String.concat ~sep:"\n") |> String.concat ~sep:"\n\n"))
;;
