(* toolchain.ml *)
open! Core

type t =
  { root : string
  ; version : string
  }

(* Windows tools emit CRLF even when run from WSL. *)
let strip_lines output = String.split_lines output |> List.map ~f:String.strip

module Cable = struct
  type t =
    { index : int
    ; name : string
    ; device : string option
    }
  [@@deriving sexp_of, equal]

  let parse output =
    (* 1) USB-Blaster [USB-0]
         020F30DD   10M50DA(.|ES)/10M50DC *)
    List.fold (strip_lines output) ~init:[] ~f:(fun cables line ->
      match String.lsplit2 line ~on:')' with
      | Some (index, name) when Option.is_some (Int.of_string_opt (String.strip index)) ->
        { index = Int.of_string (String.strip index)
        ; name = String.strip name
        ; device = None
        }
        :: cables
      | _ ->
        (match cables with
         | [] -> cables
         | cable :: rest ->
           if String.is_empty line || Option.is_some cable.device
           then cables
           else (
             match
               String.split line ~on:' ' |> List.filter ~f:(Fn.non String.is_empty)
             with
             (* An idcode followed by a device name. Anything else on an indented line
                is a diagnostic, e.g. the broken-chain message. *)
             | [ _idcode; device ] -> { cable with device = Some device } :: rest
             | _ -> cables)))
    |> List.rev
  ;;
end

let root t = t.root
let version t = t.version

(* The Stdlib versions of these raise instead of returning false when the process can't
   stat something, e.g. a broken symlink or a permission-denied entry under a directory
   being searched. If we can't read it, it isn't a Quartus install, so false is the
   answer we want. *)
let exists path =
  try Stdlib.Sys.file_exists path with
  | _ -> false
;;

let is_directory path =
  try Stdlib.Sys.is_directory path with
  | _ -> false
;;

(* Windows and WSL installs have .exe on the end; Linux ones don't. *)
let executable_suffixes = [ ""; ".exe" ]

let tool_directories root =
  [ root ^/ "bin64"
  ; root ^/ "bin" (* Some of the Nios II tools aren't under quartus/ at all. *)
  ; Filename.dirname root ^/ "nios2eds" ^/ "bin"
  ]
;;

let find_tool root name =
  List.find_map (tool_directories root) ~f:(fun dir ->
    List.find_map executable_suffixes ~f:(fun suffix ->
      let path = dir ^/ name ^ suffix in
      Option.some_if (exists path) path))
;;

let bin t name =
  match find_tool t.root name with
  | Some path -> path
  | None ->
    raise_s
      [%message
        "No such tool in this Quartus install"
          ~tool:(name : string)
          ~searched:(tool_directories t.root : string list)]
;;

let subdirectories dir =
  match Stdlib.Sys.readdir dir with
  | entries ->
    Array.to_list entries
    |> List.sort ~compare:String.compare
    |> List.filter_map ~f:(fun entry ->
      let path = dir ^/ entry in
      Option.some_if (is_directory path) path)
  | exception _ -> []
;;

(* Comparing as int lists means "18.1.0.625" and "18.1" both sort sensibly. *)
let version_key version =
  String.split version ~on:'.' |> List.filter_map ~f:Int.of_string_opt
;;

let read_version root =
  let from_file =
    match In_channel.read_lines (root ^/ "version.txt") with
    | lines ->
      List.find_map lines ~f:(fun line ->
        match String.lsplit2 (String.strip line) ~on:'=' with
        | Some ("Version", value) ->
          (* The file says 18.1.0.625, but the version people use is the first three
             parts of that. *)
          String.split value ~on:'.'
          |> (fun parts -> List.take parts 3)
          |> String.concat ~sep:"."
          |> Option.some
        | _ -> None)
    | exception _ -> None
  in
  match from_file with
  | Some version -> version
  (* No version.txt, so fall back to the directory name: .../18.1/quartus. *)
  | None -> Filename.basename (Filename.dirname root)
;;

(* Typical vendor directory names checked directly *)
let vendor_directories = [ "intelFPGA_lite"; "intelFPGA"; "altera" ]

let search_prefixes () =
  List.concat
    [ [ "/opt" ]
    ; Option.to_list (Sys.getenv "HOME")
      (* Windows installs, for when we're running under WSL. These are hardcoded on
         purpose. We used to enumerate /mnt and list the root of every mounted drive,
         which is more of the user's machine than we have any business reading, and would
         hang on a disconnected network mount. Anyone with Quartus somewhere else can say
         so with QUARTUS_ROOTDIR or -quartus-root. *)
    ; [ "/mnt/c"; "/mnt/d" ]
    ]
;;

(* Note this only ever reads <prefix>/<vendor>, never <prefix> itself. On a machine with
   no Quartus that comes to a handful of readdir calls that immediately fail. *)
let known_locations () =
  List.concat_map (search_prefixes ()) ~f:(fun prefix ->
    List.concat_map vendor_directories ~f:(fun vendor ->
      subdirectories (prefix ^/ vendor)
      |> List.map ~f:(fun version_dir -> version_dir ^/ "quartus")))
;;

let on_path () =
  Sys.getenv "PATH"
  |> Option.value ~default:""
  |> String.split ~on:':'
  |> List.filter_map ~f:(fun dir ->
    if
      List.exists executable_suffixes ~f:(fun suffix ->
        exists (dir ^/ "quartus_sh" ^ suffix))
    then Some (Filename.dirname dir)
    else None)
;;

(* A directory named like an install doesn't mean there is one, so check for the tool. *)
let install_at root =
  match find_tool root "quartus_sh" with
  | Some _ -> Some { root; version = read_version root }
  | None -> None
;;

(* Someone who names a directory explicitly gets an error if it's wrong, rather than
   quietly getting a different install. Guessing after being told is worse than failing. *)
let use_exactly ~what candidates =
  match List.find_map candidates ~f:install_at with
  | Some install -> Ok install
  | None ->
    Or_error.error_s
      [%message
        "No Quartus install where you said"
          ~what
          ~checked:(candidates : string list)
          ~looked_for:"quartus_sh under bin64/ or bin/"]
;;

let find ?hint () =
  (* Either form is reasonable to be given, so try the install directory and the quartus
     directory inside it. *)
  let both dir = [ dir; dir ^/ "quartus" ] in
  match hint, Sys.getenv "QUARTUS_ROOTDIR" with
  | Some hint, _ -> use_exactly ~what:"-quartus-root" (both hint)
  | None, Some root -> use_exactly ~what:"QUARTUS_ROOTDIR" (both root)
  | None, None ->
    let candidates = on_path () @ known_locations () in
    let installs =
      List.filter_map candidates ~f:install_at
      |> List.dedup_and_sort ~compare:(fun a b -> String.compare a.root b.root)
    in
    (match
       List.max_elt installs ~compare:(fun a b ->
         List.compare Int.compare (version_key a.version) (version_key b.version))
     with
     | Some install -> Ok install
     | None ->
       Or_error.error_s
         [%message
           "No Quartus install found"
             ~searched:(candidates : string list)
             ~hint:"set QUARTUS_ROOTDIR, or pass -quartus-root DIR"])
;;

(* A Windows install run from WSL, as opposed to a Linux one. *)
let is_windows_install t = String.is_prefix t.root ~prefix:"/mnt/"

let check_build_directory t ~dir =
  if not (is_windows_install t)
  then Ok ()
  else (
    let resolved =
      match Filename_unix.realpath dir with
      | path -> path
      (* The directory does not exist, or cannot be read. Whatever runs next reports that
         better than a guess here would. *)
      | exception _ -> dir
    in
    if String.is_prefix resolved ~prefix:"/mnt/"
    then Ok ()
    else
      Or_error.error_s
        [%message
          "A Windows Quartus install cannot build in a directory Windows cannot see"
            ~quartus:(t.root : string)
            ~(dir : string)
            ~(resolved : string)
            ~hint:
              "put the project under /mnt/c/... . From the Linux side of WSL the fitter \
               fails on a path it cannot open, several hundred lines into its log"])
;;

(* [on_output] is called with each line as it is read, which keeps a compile from
   being a silent long pause. *)
let run ?on_output t tool args ~dir =
  let command =
    List.map (bin t tool :: args) ~f:Filename.quote |> String.concat ~sep:" "
  in
  let channel =
    Core_unix.open_process_in
      (Printf.sprintf "cd %s && %s 2>&1" (Filename.quote dir) command)
  in
  let output =
    match on_output with
    | None -> In_channel.input_all channel
    | Some on_output ->
      let lines = Buffer.create 4096 in
      let rec read () =
        match In_channel.input_line channel with
        | None -> ()
        | Some line ->
          Buffer.add_string lines line;
          Buffer.add_char lines '\n';
          on_output line;
          read ()
      in
      read ();
      Buffer.contents lines
  in
  let status = Core_unix.close_process_in channel in
  output, status
;;

(* Quartus writes progress to stdout, so a long-running tool goes to stderr here. That
   keeps it clear of anything the program prints for its own output. *)
let echo line = Out_channel.fprintf Out_channel.stderr "%s\n%!" line

(* Quartus prints the reason for a failure a long way above its summary, and can exit
   non-zero with nothing obviously wrong near the end of the log. *)
let diagnostics output =
  strip_lines output
  |> List.filter ~f:(fun line ->
    String.is_prefix line ~prefix:"Error"
    || String.is_prefix line ~prefix:"Critical Warning")
;;

(* The structured messages Quartus wrote for the stages that ran. A compile
   that died before writing any .qmsg falls back to scanning stdout. *)
let structured_diagnostics ~dir ~project =
  match Quartus_message.of_db_dir ~project (dir ^/ "db") with
  | Error _ -> []
  | Ok messages ->
    List.filter messages ~f:(fun message ->
      Quartus_message.compare_severity message.severity Critical_warning >= 0)
    |> List.map ~f:Quartus_message.to_string_hum
;;

let check ?(structured = []) ~what ~tool ~output ~status () =
  let diagnostics =
    match structured with
    | [] -> diagnostics output
    | structured -> structured
  in
  let failed_outright =
    match status with
    | Ok () -> false
    | Error _ -> true
  in
  let has_errors =
    List.exists diagnostics ~f:(fun line -> String.is_prefix line ~prefix:"Error")
  in
  if (not failed_outright) && not has_errors
  then Ok ()
  else
    Or_error.error_s
      [%message
        what
          ~(tool : string)
          ~exit_status:(status : Core_unix.Exit_or_signal.t)
          ~(diagnostics : string list)]
;;

let compile ?(on_output = echo) t ~dir ~project =
  let open Or_error.Let_syntax in
  let%bind () = check_build_directory t ~dir in
  let output, status =
    run ~on_output t "quartus_sh" [ "--flow"; "compile"; project ] ~dir
  in
  match
    check
      ~structured:(structured_diagnostics ~dir ~project)
      ~what:"Quartus compilation failed"
      ~tool:"quartus_sh"
      ~output
      ~status
      ()
  with
  | Error _ as error -> error
  | Ok () ->
    (* The point of returning the report rather than unit: a compile that "worked" still
       has to be checked for timing, resources and warnings nobody has looked at. *)
    Report.of_output_dir ~db_dir:(dir ^/ "db") ~project (dir ^/ "output_files")
;;

let chain_unreadable output =
  String.is_substring output ~substring:"JTAG chain broken"
  || String.is_substring output ~substring:"Unable to read device chain"
;;

let cables t =
  let pause () = Core_unix.nanosleep 0.5 |> (ignore : float -> unit) in
  let rec go attempts_left =
    let output, status = run t "jtagconfig" [] ~dir:"." in
    (* jtagconfig exits 4 with this message when nothing is plugged in. That's not a
       failure. It only means there's no board. *)
    if String.is_substring output ~substring:"No JTAG hardware available"
    then Ok []
    else if chain_unreadable output && attempts_left > 0
    then (
      pause ();
      go (attempts_left - 1))
    else (
      match check ~what:"jtagconfig failed" ~tool:"jtagconfig" ~output ~status () with
      | Ok () -> Ok (Cable.parse output)
      | Error _ as error when attempts_left <= 0 -> error
      | Error _ ->
        pause ();
        go (attempts_left - 1))
  in
  (* One attempt plus two retries; see the note on [cables] in the .mli. *)
  go 2
;;

let program t ~sof ?cable ?(device_index = 1) () =
  let open Or_error.Let_syntax in
  let dir = Filename.dirname sof in
  let%bind () = check_build_directory t ~dir in
  let cable = Option.value cable ~default:"1" in
  let output, status =
    run
      t
      "quartus_pgm"
      [ "-c"
      ; cable
      ; "-m"
      ; "JTAG"
      ; "-o"
      ; Printf.sprintf "P;%s@%d" (Filename.basename sof) device_index
      ]
      ~dir
  in
  match check ~what:"Programming failed" ~tool:"quartus_pgm" ~output ~status () with
  | Ok () -> Ok ()
  | Error error ->
    (* Most of what goes wrong here is the chain rather than the file: no board, a second
       cable, an FPGA that is not at [device_index], etc. *)
    let chain =
      match cables t with
      | Ok [] -> [%message "jtagconfig found no cables"]
      | Ok cables -> [%sexp (cables : Cable.t list)]
      | Error error -> [%message "jtagconfig failed as well" ~_:(error : Error.t)]
    in
    Error (Error.tag_arg error "JTAG chain" chain [%sexp_of: Sexp.t])
;;

(* Currently verified against Quartus 18.1 and a DE10-Lite:

     quartus_cpf -c blinker.sof blinker.pof

   There is deliberately no -d. That option names a configuration device, and MAX 10
   holds its configuration on the same die as the logic, so there isn't one: passing the
   part gives "Error (213035): Configuration device 10M50DAF484 is illegal". The legal
   values are the EPCS and EPCQ serial devices, which is the Cyclone case that [to_jic]
   handles. *)
let to_pof t ~sof ~pof =
  let open Or_error.Let_syntax in
  let dir = Filename.dirname sof in
  let%bind () = check_build_directory t ~dir in
  let output, status =
    run t "quartus_cpf" [ "-c"; Filename.basename sof; Filename.basename pof ] ~dir
  in
  check ~what:"Conversion to .pof failed" ~tool:"quartus_cpf" ~output ~status ()
;;

(* -d is the serial configuration device holding the image, -s the FPGA that loads it.

   TODO: currently half verified. Both names are accepted by quartus_cpf 18.1 
   (-d EPCS64 -s EP4CE115 gets as far as "Configuration device EPCS64 cannot configure
   device 10M50DAF484"), but the conversion has never been run on a Cyclone .sof, and
   the spelling -s wants for a device is not certain: "EP4CE115" works, the full
   ordering code has not been tried. *)
let to_jic t ~sof ~jic ~device ~configuration_device =
  let open Or_error.Let_syntax in
  let dir = Filename.dirname sof in
  let%bind () = check_build_directory t ~dir in
  let output, status =
    run
      t
      "quartus_cpf"
      [ "-c"
      ; "-d"
      ; configuration_device
      ; "-s"
      ; device
      ; Filename.basename sof
      ; Filename.basename jic
      ]
      ~dir
  in
  check ~what:"Conversion to .jic failed" ~tool:"quartus_cpf" ~output ~status ()
;;

let flash_operations image =
  match snd (Filename.split_extension image) with
  (* A .pof goes into flash on the FPGA's own die, so programming it is the whole job.
     A .jic is written through a serial flash loader, a small design that has to be
     configured into the FPGA first, which is what I does. *)
  | Some "pof" -> Ok "P"
  | Some "jic" -> Ok "IPV"
  | _ ->
    Or_error.error_s
      [%message
        "Not a configuration image"
          ~_:(image : string)
          ~expected:"a .pof (MAX 10) or a .jic (an EPCS/EPCQ configuration device)"]
;;

let program_flash ?(on_output = echo) t ~image ?cable ?(device_index = 1) () =
  let open Or_error.Let_syntax in
  let dir = Filename.dirname image in
  let%bind () = check_build_directory t ~dir in
  let cable = Option.value cable ~default:"1" in
  match flash_operations image with
  | Error _ as error -> error
  | Ok operations ->
    let output, status =
      run
        ~on_output
        t
        "quartus_pgm"
        [ "-c"
        ; cable
        ; "-m"
        ; "JTAG"
        ; "-o"
        ; Printf.sprintf "%s;%s@%d" operations (Filename.basename image) device_index
        ]
        ~dir
    in
    check ~what:"Flash programming failed" ~tool:"quartus_pgm" ~output ~status ()
;;
