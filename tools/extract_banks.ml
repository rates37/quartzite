(* extract_banks.ml *)

(* Turns a Quartus .pin file into the OCaml bank map a device module exposes as
   [pin_banks].

     dune exec tools/extract_banks.exe -- <file>.pin Banks_10m50daf484 \
       > src/devices/max10/banks_10m50daf484.ml

   Any compile of any design produces a .pin file listing every pin of the package,
   including the ones the design does not use, so one compile is enough for a package.
   Power, ground and the dedicated configuration and JTAG pins are left out: a board pin
   assigned to one of those is an error, and [Io_bank.check] reports it as a location the
   package has no signal pin at. *)

open! Core

(* Pins that can never carry a design's signal, even where the .pin file gives them a bank.
   Cyclone IV E lists its dedicated configuration and JTAG pins with the bank they sit in.
   MAX 10 lists its configuration pins with no bank, and its JTAG pins as dual-purpose,
   e.g. "~ALTERA_TDO~", which a design can take over. Quartus writes a dual-purpose pin's
   name inside tildes, so matching the bare name drops only the dedicated ones. The names
   are the ones in the .pin files of an EP4CE115F29C7 and a 10M50DAF484C7G. *)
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
      (* A bank's own VCCIO pins are in that bank and carry no signal, so they are in the
         file with a bank column and must not be in the map. Dropping them and the
         dedicated pins makes the count come out at the number of user I/O the fit report
         reports pins out of: 360 on a 10M50DAF484, 529 on an EP4CE115F29. *)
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
