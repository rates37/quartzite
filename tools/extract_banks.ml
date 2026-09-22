open! Core

let is_dedicated name =
  List.mem
    [ "TCK"; "TDI"; "TDO"; "TMS"; "nCONFIG"; "nSTATUS"; "nCE"; "CONF_DONE" ]
    name
    ~equal:String.equal
  ||
  match String.chop_prefix name ~prefix:"MSEL" with
  | Some digits ->
    (not (String.is_empty digits)) && String.for_all digits ~f:Char.is_digit
  | None -> false
;;

let quartus_version text =
  String.split_lines text
  |> List.find_map ~f:(fun line ->
    String.chop_prefix (String.strip line) ~prefix:"Quartus Prime Version ")
  |> Option.value ~default:"unknown"
;;

let device text =
  String.split_lines text
  |> List.find_map ~f:(fun line ->
    let line = String.strip line in
    if String.is_prefix line ~prefix:"CHIP"
    then
      String.substr_index line ~pattern:"ASSIGNED TO AN:"
      |> Option.map ~f:(fun index ->
        String.drop_prefix line (index + String.length "ASSIGNED TO AN:") |> String.strip)
    else None)
  |> Option.value ~default:"unknown"
;;

let () =
  let argv = Sys.get_argv () in
  if Array.length argv <> 3 then failwith "usage: extract_banks <file>.pin <Module_name>";
  let path = argv.(1) in
  let module_name = argv.(2) in
  let text = In_channel.read_all path in
  let banks =
    Quartzite.Report.pin_assignments_of_string text
    |> List.filter_map ~f:(fun (assignment : Quartzite.Report.pin_assignment) ->
      match assignment.io_bank, String.lowercase assignment.direction with
      | None, _ | _, "power" | _, "gnd" -> None
      | Some _, _ when is_dedicated assignment.name -> None
      | Some bank, _ -> Some (assignment.location, bank))
    |> List.dedup_and_sort ~compare:[%compare: string * string]
  in
  if List.is_empty banks then failwith "no pin-out table with an I/O bank column";
  printf
    "(* %s.ml *)\n\n\
     (* GENERATED FILE, do not edit. Reproduce it with\n\n\
    \     dune exec tools/extract_banks.exe -- <file>.pin %s\n\n\
    \   This one was extracted from\n\n\
    \     pin file: %s\n\
    \     quartus:  %s\n\
    \     device:   %s\n\n\
    \   %d pins of the package can carry a signal and are listed here, which is the\n\
    \   number a fit report counts its pin usage out of. Power, ground, each bank's own\n\
    \   VCCIO pins and the dedicated configuration and JTAG pins are left out. *)\n\n\
     let pin_banks =\n"
    (String.lowercase module_name)
    module_name
    (Filename.basename path)
    (quartus_version text)
    (device text)
    (List.length banks);
  List.iteri banks ~f:(fun index (location, bank) ->
    printf "  %c %S, %S\n" (if index = 0 then '[' else ';') location bank);
  printf "  ]\n;;\n"
;;
