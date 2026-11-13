open! Core

(* Turns a Quartus .pin file into the bank map a device module exposes as [pin_banks]:

     dune exec tools/extract_banks.exe -- <file>.pin Banks_10m50daf484 \
       > src/devices/max10/banks_10m50daf484.ml

   A compile of any design writes a .pin file listing every pin of the package, so one
   compile covers a package. Power, ground and dedicated configuration and JTAG pins are
   left out. [Io_bank.check] then reports a board pin assigned to one of those as a
   location with no signal pin. *)

(* Pins that never carry a design's signal, even with a bank in the .pin file. Cyclone IV E
   lists its dedicated configuration and JTAG pins with their bank. MAX 10 lists its
   configuration pins with no bank, and its JTAG pins as dual-purpose, e.g., "~ALTERA_TDO~",
   which a design can use. Quartus writes a dual-purpose name inside tildes, so matching
   the bare name only drops the dedicated pins. The names come from the .pin files of an
   EP4CE115F29C7 and a 10M50DAF484C7G.

   A design with a JTAG node in it (a JTAG master, a probe, Signal Tap) renames the JTAG
   pins altera_reserved_tck and so on, on every family. They are dedicated on Cyclone IV E
   and dual-purpose on MAX 10, and the renamed rows do not say which, so the tool refuses
   such a file.

   Cyclone V lists its active serial configuration pins with a bank, under several names
   with the first one being, e.g., "AS_DATA0, ASDO, DATA0", and the HPS pins of an SoC part
   as HPS_* and VCCRSTCLK_HPS. Its GND rows in a numbered I/O bank (7A, 9A) are ground,
   while those in a transceiver bank (B0L) are unused transceiver pins the fit report
   counts.

   With these rules each package's count matches its fit report's pin total:
   EP4CE115F29C7 529, 10M50DAF484C7G 360, EP4CGX15BF14C6 81, 5CGXFC7C7F23C8 268 and
   5CSEMA5F31C6 457. Check a new package the same way. *)
let numbered_suffix name ~prefix =
  match String.chop_prefix name ~prefix with
  | Some digits ->
    (not (String.is_empty digits)) && String.for_all digits ~f:Char.is_digit
  | None -> false
;;

let is_dedicated ~bank name =
  let name = String.strip (List.hd_exn (String.split name ~on:',')) in
  List.mem
    [ "TCK"
    ; "TDI"
    ; "TDO"
    ; "TMS"
    ; "nCONFIG"
    ; "nSTATUS"
    ; "nCE"
    ; "CONF_DONE"
    ; "DCLK"
    ; "nCSO"
    ; "VCCRSTCLK_HPS"
    ]
    name
    ~equal:String.equal
  || numbered_suffix name ~prefix:"MSEL"
  || numbered_suffix name ~prefix:"AS_DATA"
  || String.is_prefix name ~prefix:"HPS_"
  || (String.equal name "GND" && String.length bank > 0 && Char.is_digit bank.[0])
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
  if String.is_substring text ~substring:"altera_reserved_"
  then
    failwith
      "the .pin file is from a design with a JTAG node in it, which renames the JTAG \
       pins altera_reserved_*; compile an empty project for the part and use its .pin \
       file";
  let banks =
    Quartzite.Report.pin_assignments_of_string text
    |> List.filter_map ~f:(fun (assignment : Quartzite.Report.pin_assignment) ->
      match assignment.io_bank, String.lowercase assignment.direction with
      (* A bank's VCCIO pins carry a bank column and no signal. Dropping them and the
         dedicated pins gives the user I/O count a fit report uses: 360 on a 10M50DAF484,
         529 on an EP4CE115F29. *)
      | None, _ | _, "power" | _, "gnd" -> None
      | Some bank, _ when is_dedicated ~bank assignment.name -> None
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
