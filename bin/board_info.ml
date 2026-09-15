(* board_info.ml *)
open! Core
open Quartzite

let megahertz hz = Printf.sprintf "%g MHz" (Float.of_int hz /. 1e6)

let summary (entry : Board_entry.t) =
  let module B = (val entry.board) in
  let clock (clock : Clock.t) =
    Printf.sprintf
      "%s %s on %s%s"
      clock.name
      (megahertz clock.frequency_hz)
      clock.port
      (if Clock.equal clock B.primary_clock then " (primary)" else "")
  in
  let peripherals =
    match B.Peripherals.pin_groups with
    | [] -> "none"
    | groups -> List.map groups ~f:fst |> String.concat ~sep:", "
  in
  let image =
    match B.Device.configuration_image with
    | `Pof -> ".pof, into the FPGA's own flash"
    | `Jic device -> Printf.sprintf ".jic, into an external %s" device
  in
  String.concat
    ~sep:"\n"
    [ Printf.sprintf "%s: %s" entry.id B.name
    ; Printf.sprintf "  device       %s, %s" B.device (Family.to_string B.Device.family)
    ; Printf.sprintf
        "  counts       %d switches, %d keys, %d LEDs, %d seven-segment displays"
        B.num_switches
        B.num_keys
        B.num_leds
        B.num_seven_segment
    ; Printf.sprintf
        "  clocks       %s"
        (List.map B.clocks ~f:clock |> String.concat ~sep:", ")
    ; Printf.sprintf "  peripherals  %s" peripherals
    ; Printf.sprintf "  flash image  %s" image
    ; Printf.sprintf "  library      %s, module %s" entry.library entry.module_path
    ]
  ^ "\n"
;;

(* A bank map is keyed as the .pin file writes a location, "P11", and a pin table as the
   .qsf does, "PIN_P11". *)
let bare_location location =
  let location = String.uppercase location in
  Option.value (String.chop_prefix location ~prefix:"PIN_") ~default:location
;;

let pin_table (entry : Board_entry.t) =
  let module B = (val entry.board) in
  let bank =
    match B.Device.pin_banks with
    | None -> fun _ -> None
    | Some banks ->
      fun location ->
        List.Assoc.find banks (bare_location location) ~equal:(fun a b ->
          String.equal (bare_location a) b)
  in
  let header = [ "port"; "location"; "I/O standard"; "bank" ] in
  let rows (pins : Pin.t list) =
    List.map pins ~f:(fun pin ->
      [ Pin.name pin
      ; pin.location
      ; Io_standard.to_qsf_string pin.io_standard
      ; Option.value (bank pin.location) ~default:"-"
      ])
  in
  let all_rows = header :: rows B.Pins.all in
  let widths =
    List.init (List.length header) ~f:(fun column ->
      List.fold all_rows ~init:0 ~f:(fun width row ->
        Int.max width (String.length (List.nth_exn row column))))
  in
  let line row =
    List.map2_exn row widths ~f:(fun cell width -> String.pad_right cell ~len:width)
    |> String.concat ~sep:"  "
    |> String.rstrip
    |> Printf.sprintf "  %s"
  in
  let groups =
    List.map B.Pins.groups ~f:(fun (group, pins) ->
      String.concat
        ~sep:"\n"
        ((group :: line header :: List.map (rows pins) ~f:line) @ [ "" ]))
  in
  String.concat
    ~sep:"\n"
    (Printf.sprintf "%s pins (%s, %d assigned)\n" B.name B.device (List.length B.Pins.all)
     :: groups)
;;
