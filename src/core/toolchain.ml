open! Core

type t =
  { root : string
  ; version : string
  }

(* Strips the CR that Windows tools write (even when run from WSL). *)
let strip_lines output = String.split_lines output |> List.map ~f:String.strip

module Cable = struct
  module Idcode = struct
    type t = int [@@deriving equal]

    (* Hexadecimal, as jtagconfig and pgm_parts.txt print it. *)
    let sexp_of_t t = Sexp.Atom (sprintf "0x%08X" t)
  end

  module Device = struct
    type t =
      { index : int
      ; idcode : Idcode.t
      ; name : string
      }
    [@@deriving sexp_of, equal]
  end

  type t =
    { index : int
    ; name : string
    ; devices : Device.t list
    }
  [@@deriving sexp_of, equal]

  let same_part a b = a land 0x0FFF_FFFF = b land 0x0FFF_FFFF

  (* A device line under a cable starts with an eight-digit hex IDCODE. Any other line
     there is a diagnostic, e.g., the broken-chain message. *)
  let device_of_line ~index line =
    match String.split line ~on:' ' |> List.filter ~f:(Fn.non String.is_empty) with
    | idcode :: (_ :: _ as rest) when String.length idcode = 8 ->
      Option.map
        (Int.of_string_opt ("0x" ^ idcode))
        ~f:(fun idcode -> { Device.index; idcode; name = String.concat rest ~sep:" " })
    | _ -> None
  ;;

  (* jtagconfig output:

     {v
       1) USB-Blaster [USB-0]
         031050DD   10M50DA(.|ES)/10M50DC
         020B40DD   EP2C35
     v}

     Devices are numbered from 1 in chain order, the numbering quartus_pgm uses. *)
  let parse output =
    List.fold (strip_lines output) ~init:[] ~f:(fun cables line ->
      match String.lsplit2 line ~on:')' with
      | Some (index, name) when Option.is_some (Int.of_string_opt (String.strip index)) ->
        { index = Int.of_string (String.strip index)
        ; name = String.strip name
        ; devices = []
        }
        :: cables
      | _ ->
        (match cables with
         | [] -> cables
         | cable :: rest ->
           (match device_of_line ~index:(List.length cable.devices + 1) line with
            | None -> cables
            | Some device -> { cable with devices = cable.devices @ [ device ] } :: rest)))
    |> List.rev
  ;;

  let to_string_hum t =
    match t.devices with
    | [] -> sprintf "%d) %s: the chain did not read" t.index t.name
    | devices ->
      sprintf
        "%d) %s: %s"
        t.index
        t.name
        (List.map devices ~f:(fun (device : Device.t) ->
           sprintf "%d. %s (0x%08X)" device.index device.name device.idcode)
         |> String.concat ~sep:", ")
  ;;

  let select cables ~jtag_idcode =
    let matches =
      List.concat_map cables ~f:(fun cable ->
        List.filter_map cable.devices ~f:(fun (device : Device.t) ->
          if same_part jtag_idcode device.idcode then Some (cable, device) else None))
    in
    let chain = List.map cables ~f:to_string_hum in
    let hint = "pass -cable and -device-index to say which one" in
    match matches with
    | [ found ] -> Ok found
    | [] ->
      Or_error.error_s
        [%message
          "No device on the JTAG chain has the board's IDCODE"
            ~expected:(Idcode.sexp_of_t jtag_idcode : Sexp.t)
            ~(chain : string list)
            ~hint:
              "check the board is powered and its USB-Blaster is plugged in, or pass \
               -cable and -device-index"]
    | _ :: _ :: _ ->
      Or_error.error_s
        [%message
          "More than one device on the JTAG chain has the board's IDCODE"
            ~expected:(Idcode.sexp_of_t jtag_idcode : Sexp.t)
            ~candidates:
              (List.map matches ~f:(fun (cable, (device : Device.t)) ->
                 sprintf "-cable %s -device-index %d" cable.name device.index)
               : string list)
            ~(hint : string)]
  ;;
end

let root t = t.root
let version t = t.version

(* The Stdlib functions raise when the path cannot be read, e.g., a broken symlink or a
   permission error. *)
let exists path =
  try Stdlib.Sys.file_exists path with
  | _ -> false
;;

let is_directory path =
  try Stdlib.Sys.is_directory path with
  | _ -> false
;;

(* Windows installs, used from WSL, add .exe. Linux installs do not. *)
let executable_suffixes = [ ""; ".exe" ]

(* Some Nios II tools are outside quartus/. The Platform Designer tools and
   system-console are in sopc_builder/bin. *)
let tool_directories root =
  [ root ^/ "bin64"
  ; root ^/ "bin"
  ; Filename.dirname root ^/ "nios2eds" ^/ "bin"
  ; root ^/ "sopc_builder" ^/ "bin"
  ]
;;

let find_executable directories name =
  List.find_map directories ~f:(fun dir ->
    List.find_map executable_suffixes ~f:(fun suffix ->
      let path = dir ^/ name ^ suffix in
      Option.some_if (exists path) path))
;;

let find_tool root name = find_executable (tool_directories root) name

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

(* Integer lists compare "18.1.0.625" and "18.1" correctly. *)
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
          (* version.txt gives e.g., 18.1.0.625. The usual name is the first three parts. *)
          String.split value ~on:'.'
          |> (fun parts -> List.take parts 3)
          |> String.concat ~sep:"."
          |> Option.some
        | _ -> None)
    | exception _ -> None
  in
  match from_file with
  | Some version -> version
  (* No version.txt. Use the directory name, as in .../18.1/quartus. *)
  | None -> Filename.basename (Filename.dirname root)
;;

let vendor_directories = [ "intelFPGA_lite"; "intelFPGA"; "altera" ]

let search_prefixes () =
  List.concat [ [ "/opt" ]; Option.to_list (Sys.getenv "HOME"); [ "/mnt/c"; "/mnt/d" ] ]
;;

let known_locations () =
  List.concat_map (search_prefixes ()) ~f:(fun prefix ->
    List.concat_map vendor_directories ~f:(fun vendor ->
      subdirectories (prefix ^/ vendor)
      |> List.map ~f:(fun version_dir -> version_dir ^/ "quartus")))
;;

let path_directories () =
  Sys.getenv "PATH" |> Option.value ~default:"" |> String.split ~on:':'
;;

let on_path () =
  path_directories ()
  |> List.filter_map ~f:(fun dir ->
    if
      List.exists executable_suffixes ~f:(fun suffix ->
        exists (dir ^/ "quartus_sh" ^ suffix))
    then Some (Filename.dirname dir)
    else None)
;;

(* A directory named like an install is checked for quartus_sh before it counts. *)
let install_at root =
  match find_tool root "quartus_sh" with
  | Some _ -> Some { root; version = read_version root }
  | None -> None
;;

(* An install named explicitly must exist. *)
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

let is_windows_install t = String.is_prefix t.root ~prefix:"/mnt/"

let nios2_tools_directory t =
  let dir = Filename.dirname t.root ^/ "nios2eds" ^/ "bin" in
  Option.some_if (is_directory dir) dir
;;

let modelsim_names = [ "modelsim_ase"; "modelsim_ae"; "modelsim" ]
let modelsim_tool_subdirectories = [ "win32aloem"; "linuxaloem"; "win64"; "bin" ]

let modelsim_locations t =
  let beside_quartus =
    List.map modelsim_names ~f:(fun name -> Filename.dirname t.root ^/ name)
  in
  let elsewhere =
    List.concat_map (search_prefixes ()) ~f:(fun prefix ->
      List.concat_map vendor_directories ~f:(fun vendor ->
        List.concat_map
          (subdirectories (prefix ^/ vendor))
          ~f:(fun version_dir ->
            List.map modelsim_names ~f:(fun name -> version_dir ^/ name))))
    |> List.sort ~compare:(fun a b ->
      let version path = version_key (Filename.basename (Filename.dirname path)) in
      List.compare Int.compare (version b) (version a))
  in
  List.stable_dedup (beside_quartus @ elsewhere) ~compare:String.compare
;;

let vsim t =
  let locations = modelsim_locations t in
  let directories =
    List.concat_map locations ~f:(fun location ->
      List.map modelsim_tool_subdirectories ~f:(fun subdirectory ->
        location ^/ subdirectory))
    @ path_directories ()
  in
  match find_executable directories "vsim" with
  | Some path -> Ok path
  | None ->
    Or_error.error_s
      [%message
        "No ModelSim install found"
          ~searched:(locations : string list)
          ~hint:
            "ModelSim is a component of the Quartus Prime Lite installer and is not \
             installed with Quartus itself. Install it, or put vsim on PATH"]
;;

let check_build_directory t ~dir =
  if not (is_windows_install t)
  then Ok ()
  else (
    let resolved =
      match Filename_unix.realpath dir with
      | path -> path
      | exception _ -> dir
    in
    if String.is_prefix resolved ~prefix:"/mnt/"
    then Ok ()
    else
      Or_error.error_s
        [%message
          "A Windows Quartus install cannot build in a directory outside /mnt/"
            ~quartus:(t.root : string)
            ~(dir : string)
            ~(resolved : string)
            ~hint:
              "put the project under /mnt/c/... . From the Linux side of WSL the fitter \
               fails on a path it cannot open, several hundred lines into its log"])
;;

let shell_command executable args ~dir =
  let command =
    List.map (executable :: args) ~f:Filename.quote |> String.concat ~sep:" "
  in
  Printf.sprintf "cd %s && %s" (Filename.quote dir) command
;;

(* With [on_output], each line is passed on as it is read, so a long compile shows progress.
   Without it the output is read in one piece. *)
let run_executable ?on_output executable args ~dir =
  let channel =
    Core_unix.open_process_in (shell_command executable args ~dir ^ " 2>&1")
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

let run ?on_output t tool args ~dir = run_executable ?on_output (bin t tool) args ~dir

(* Progress goes to stderr, apart from anything the program prints on stdout. *)
let echo line = Out_channel.fprintf Out_channel.stderr "%s\n%!" line

let diagnostics output =
  strip_lines output
  |> List.filter ~f:(fun line ->
    String.is_prefix line ~prefix:"Error"
    || String.is_prefix line ~prefix:"Critical Warning")
;;

let clear_messages ~dir ~project =
  let db = dir ^/ "db" in
  match Stdlib.Sys.readdir db with
  | exception _ -> ()
  | entries ->
    Array.iter entries ~f:(fun entry ->
      if
        String.is_prefix entry ~prefix:(project ^ ".")
        && String.is_suffix entry ~suffix:".qmsg"
      then Stdlib.Sys.remove (db ^/ entry))
;;

let structured_diagnostics ~dir ~project =
  match Quartus_message.of_db_dir ~project (dir ^/ "db") with
  | Error _ -> []
  | Ok messages ->
    List.filter messages ~f:(fun message ->
      Quartus_message.compare_severity message.severity Critical_warning >= 0)
    |> List.map ~f:Quartus_message.to_string_hum
;;

(* Quartus prints the cause of a failure far above its summary, and can exit non-zero with
   nothing obvious at the end of the log. [structured] holds the .qmsg diagnostics. *)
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

let output_files dir = dir ^/ "output_files"
let db dir = dir ^/ "db"

let compile ?(on_output = echo) t ~dir ~project =
  let open Or_error.Let_syntax in
  let%bind () = check_build_directory t ~dir in
  clear_messages ~dir ~project;
  let output, status =
    run ~on_output t "quartus_sh" [ "--flow"; "compile"; project ] ~dir
  in
  let%bind () =
    check
      ~structured:(structured_diagnostics ~dir ~project)
      ~what:"Quartus compilation failed"
      ~tool:"quartus_sh"
      ~output
      ~status
      ()
  in
  Report.of_output_dir ~db_dir:(db dir) ~project (output_files dir)
;;

let at_least_critical messages =
  List.filter messages ~f:(fun (message : Quartus_message.t) ->
    Quartus_message.compare_severity message.severity Critical_warning >= 0)
;;

let stage_qmsg ~dir ~project ~stage = db dir ^/ sprintf "%s.%s.qmsg" project stage

let clear_stage_messages ~dir ~project ~stages =
  List.iter stages ~f:(fun stage ->
    let file = stage_qmsg ~dir ~project ~stage in
    if exists file then Stdlib.Sys.remove file)
;;

let stage_messages ~dir ~project ~stage =
  let file = stage_qmsg ~dir ~project ~stage in
  if exists file
  then Quartus_message.of_qmsg_file file |> Result.ok |> Option.value ~default:[]
  else []
;;

let run_stage
      ?(on_output = echo)
      ?(args = [])
      t
      ~tool
      ~stage
      ~invalidates
      ~what
      ~dir
      ~project
  =
  let open Or_error.Let_syntax in
  let%bind () = check_build_directory t ~dir in
  clear_stage_messages ~dir ~project ~stages:(stage :: invalidates);
  let output, status = run ~on_output t tool (args @ [ project ]) ~dir in
  let messages = stage_messages ~dir ~project ~stage in
  let%map () =
    check
      ~structured:(at_least_critical messages |> List.map ~f:Quartus_message.to_string_hum)
      ~what
      ~tool
      ~output
      ~status
      ()
  in
  messages
;;

let synthesize ?on_output t ~dir ~project =
  run_stage
    ?on_output
    t
    ~tool:"quartus_map"
    ~stage:"map"
    ~invalidates:[ "fit"; "sta"; "asm" ]
    ~what:"Analysis and synthesis failed"
    ~dir
    ~project
;;

let fit ?on_output t ~dir ~project =
  run_stage
    ?on_output
    t
    ~tool:"quartus_fit"
    ~stage:"fit"
    ~invalidates:[ "sta"; "asm" ]
    ~what:"Fitting failed"
    ~dir
    ~project
;;

let assemble ?on_output t ~dir ~project =
  run_stage
    ?on_output
    t
    ~tool:"quartus_asm"
    ~stage:"asm"
    ~invalidates:[]
    ~what:"Assembly failed"
    ~dir
    ~project
;;

let sta ?on_output t ~dir ~project =
  let open Or_error.Let_syntax in
  let%bind (_ : Quartus_message.t list) =
    run_stage
      ?on_output
      t
      ~tool:"quartus_sta"
      ~stage:"sta"
      ~invalidates:[]
      ~what:"Timing analysis failed"
      ~dir
      ~project
  in
  Report.timing_of_output_dir ~db_dir:(db dir) ~project (output_files dir)
;;

let early_timing_estimate ?on_output t ~dir ~project =
  let open Or_error.Let_syntax in
  let%bind (_ : Quartus_message.t list) = synthesize ?on_output t ~dir ~project in
  let%bind (_ : Quartus_message.t list) =
    run_stage
      ?on_output
      t
      ~tool:"quartus_fit"
      ~args:[ "--early_place" ]
      ~stage:"fit"
      ~invalidates:[ "sta"; "asm" ]
      ~what:"Early placement failed"
      ~dir
      ~project
  in
  sta ?on_output t ~dir ~project
;;

module Stage = struct
  (* In the order quartus_sh --flow compile runs them. *)
  type t =
    | Synthesis
    | Fit
    | Assembler
    | Timing
  [@@deriving sexp_of, compare, equal, enumerate]
end

(* TODO: only DONE, FIT and SOURCE have been seen. Whether a change to a .qsys, a .qip or
   a memory initialisation file alone gives SOURCE is not tested yet. *)
let stage_of_smart_action answer =
  match String.strip answer with
  | "DONE" | "DRC" | "EDA" -> None
  | "ASM" -> Some Stage.Assembler
  | "TAN" | "DAT" -> Some Timing
  | answer when String.is_prefix answer ~prefix:"FIT" -> Some Fit
  | _ -> Some Synthesis
;;

let smart_action_prefix = "SMART_ACTION="

let first_stale t ~dir ~project =
  let open Or_error.Let_syntax in
  let%bind () = check_build_directory t ~dir in
  (* [--determine_smart_action] asks the same question, but also writes a .chg file into
     the project directory. *)
  let output, status =
    run
      ~on_output:ignore
      t
      "quartus_sh"
      [ "--tcl_eval"
      ; "load_package"
      ; "flow"
      ; ";"
      ; "project_open"
      ; project
      ; ";"
      ; "puts"
      ; smart_action_prefix ^ "[determine_smart_action -ignore_prev_todo]"
      ; ";"
      ; "project_close"
      ]
      ~dir
  in
  let%bind () =
    check
      ~what:"Asking Quartus which stages are stale failed"
      ~tool:"quartus_sh"
      ~output
      ~status
      ()
  in
  match
    List.find_map (strip_lines output) ~f:(String.chop_prefix ~prefix:smart_action_prefix)
  with
  | Some answer -> Ok (stage_of_smart_action answer)
  | None ->
    Or_error.error_s
      [%message
        "Quartus printed no smart action"
          ~tool:"quartus_sh"
          ~output:(strip_lines output : string list)]
;;

let compile_from ?on_output t ~dir ~project ~(from : Stage.t option) =
  let open Or_error.Let_syntax in
  let read_report () =
    Report.of_output_dir ~db_dir:(db dir) ~project (output_files dir)
  in
  let runs stage =
    match from with
    | None -> false
    | Some from -> Stage.compare stage from >= 0
  in
  match from with
  | Some Synthesis -> compile ?on_output t ~dir ~project
  | None -> read_report ()
  | Some _ ->
    let%bind () =
      if runs Fit then fit ?on_output t ~dir ~project |> Or_error.ignore_m else return ()
    in
    let%bind () =
      if runs Assembler
      then assemble ?on_output t ~dir ~project |> Or_error.ignore_m
      else return ()
    in
    let%bind (_ : Report.t) = sta ?on_output t ~dir ~project in
    read_report ()
;;

let seed_line_names = [ "SEED"; "NUM_PARALLEL_PROCESSORS" ]

let with_seed ~qsf ~seed ~processors =
  let kept =
    String.split_lines qsf
    |> List.filter ~f:(fun line ->
      match
        String.split (String.strip line) ~on:' '
        |> List.filter ~f:(Fn.non String.is_empty)
      with
      | "set_global_assignment" :: "-name" :: name :: _ ->
        not (List.mem seed_line_names (String.uppercase name) ~equal:String.equal)
      | _ -> true)
  in
  String.concat
    ~sep:"\n"
    (kept
     @ [ ""
       ; "# Seed sweep"
       ; Printf.sprintf "set_global_assignment -name SEED %d" seed
       ; Printf.sprintf
           "set_global_assignment -name NUM_PARALLEL_PROCESSORS %d"
           processors
       ])
  ^ "\n"
;;

let quartus_output_directories =
  [ "db"; "incremental_db"; "output_files"; "greybox_tmp"; "qdb"; "simulation" ]
;;

let seeds_directory = "seeds"
let sweep_log = "compile.log"

let processor_count () =
  match Core_unix.sysconf NPROCESSORS_ONLN with
  | Some count when Int64.(count > 0L) -> Int64.to_int_exn count
  | _ -> 1
;;

let slowest_fmax_mhz report =
  List.filter_map (Report.timing report) ~f:(fun (timing : Report.timing) ->
    Option.first_some timing.restricted_fmax_mhz timing.fmax_mhz)
  |> List.min_elt ~compare:Float.compare
;;

let sweep_seeds ?jobs ?(on_output = echo) t ~dir ~project ~seeds =
  let open Or_error.Let_syntax in
  let%bind () = check_build_directory t ~dir in
  let%bind () =
    match seeds, List.find_a_dup seeds ~compare:Int.compare with
    | [], _ -> Or_error.error_s [%message "A seed sweep needs at least one seed"]
    | _, Some seed ->
      Or_error.error_s
        [%message
          "A seed appears twice in the sweep"
            (seed : int)
            ~hint:"each seed compiles into a directory of its own, named by the seed"]
    | _, None -> Ok ()
  in
  let qsf_file = dir ^/ project ^ ".qsf" in
  let%bind qsf =
    Or_error.try_with (fun () -> In_channel.read_all qsf_file)
    |> Or_error.tag_s
         ~tag:
           [%message
             "No project to sweep"
               ~expected:(qsf_file : string)
               ~hint:"emit the project into that directory first"]
  in
  let processors_available = processor_count () in
  let jobs =
    Option.value jobs ~default:processors_available
    |> Int.min (List.length seeds)
    |> Int.max 1
  in
  (* Unset, each compile uses the whole machine, and [jobs] of them oversubscribe it. *)
  let processors = Int.max 1 (processors_available / jobs) in
  let seed_dir seed = dir ^/ seeds_directory ^/ Printf.sprintf "seed_%d" seed in
  let%bind () =
    Or_error.try_with (fun () ->
      List.iter seeds ~f:(fun seed ->
        let seed_dir = seed_dir seed in
        (* Copied without the Quartus output directories, so each seed starts with no db/
           and needs no [clear_messages]. *)
        Directory_tree.remove seed_dir;
        Directory_tree.copy
          ~src:dir
          ~dst:seed_dir
          ~skip:(seeds_directory :: quartus_output_directories);
        Out_channel.write_all
          (seed_dir ^/ project ^ ".qsf")
          ~data:(with_seed ~qsf ~seed ~processors)))
  in
  let start seed =
    let command =
      shell_command
        (bin t "quartus_sh")
        [ "--flow"; "compile"; project ]
        ~dir:(seed_dir seed)
      (* A log file per compile. Several children writing to pipes read one at a time block
         once a pipe fills. *)
      ^ Printf.sprintf " > %s 2>&1" sweep_log
    in
    on_output (Printf.sprintf "seed %d: compiling in %s" seed (seed_dir seed));
    Core_unix.fork_exec ~prog:"/bin/sh" ~argv:[ "/bin/sh"; "-c"; command ] ()
  in
  let rec wait ~pending ~running ~finished =
    match pending, running with
    | [], [] -> finished
    | seed :: pending, _ when List.length running < jobs ->
      wait ~pending ~running:((start seed, seed) :: running) ~finished
    | _ ->
      let pid, status = Core_unix.wait `Any in
      (match List.Assoc.find running pid ~equal:Pid.equal with
       | None -> wait ~pending ~running ~finished
       | Some seed ->
         on_output (Printf.sprintf "seed %d: finished" seed);
         wait
           ~pending
           ~running:(List.Assoc.remove running pid ~equal:Pid.equal)
           ~finished:((seed, status) :: finished))
  in
  let finished = wait ~pending:seeds ~running:[] ~finished:[] in
  let%map results =
    List.map seeds ~f:(fun seed ->
      let dir = seed_dir seed in
      let status = List.Assoc.find_exn finished seed ~equal:Int.equal in
      let output =
        Option.try_with (fun () -> In_channel.read_all (dir ^/ sweep_log))
        |> Option.value ~default:""
      in
      (let%bind () =
         check
           ~structured:(structured_diagnostics ~dir ~project)
           ~what:"Quartus compilation failed"
           ~tool:"quartus_sh"
           ~output
           ~status
           ()
       in
       let%map report =
         Report.of_output_dir ~db_dir:(dir ^/ "db") ~project (dir ^/ "output_files")
       in
       seed, report)
      |> Or_error.tag_s ~tag:[%message "" (seed : int) ~log:(dir ^/ sweep_log : string)])
    |> Or_error.combine_errors
  in
  List.stable_sort results ~compare:(fun (_, a) (_, b) ->
    Option.compare Float.compare (slowest_fmax_mhz b) (slowest_fmax_mhz a))
;;

let generated_directories = seeds_directory :: quartus_output_directories

module Clean = struct
  type t =
    { removed : string list
    ; kept : (string * string) list
    }
  [@@deriving sexp_of]

  let to_string_hum { removed; kept } =
    let lines =
      List.map removed ~f:(sprintf "removed %s")
      @ List.map kept ~f:(fun (file, why) -> sprintf "kept %s: %s" file why)
    in
    match lines with
    | [] -> "nothing to remove\n"
    | lines -> String.concat (List.map lines ~f:(fun line -> line ^ "\n"))
  ;;
end

let modified_by_hand = "changed since quartzite wrote it"

let files_to_clean ~dir ~force =
  let open Or_error.Let_syntax in
  match Manifest.load ~dir with
  | Ok manifest ->
    let removed, kept =
      List.partition_map (Manifest.entries manifest ~dir) ~f:(fun (file, status) ->
        match status with
        | Unchanged -> First file
        | Missing -> Second None
        | Modified -> if force then First file else Second (Some (file, modified_by_hand)))
    in
    Ok (removed @ [ Manifest.file_name ], List.filter_opt kept)
  | Error error ->
    if not force
    then
      Error
        (Error.tag
           error
           ~tag:
             "Without a manifest nothing here can be told apart from a file you wrote \
              yourself. -force removes the directory's contents anyway")
    else (
      let%map entries = Or_error.try_with (fun () -> Stdlib.Sys.readdir dir) in
      ( Array.to_list entries
        |> List.sort ~compare:String.compare
        |> List.filter ~f:(fun entry ->
          not (List.mem generated_directories entry ~equal:String.equal))
      , [] ))
;;

let clean ~dir ~all ~force =
  let open Or_error.Let_syntax in
  let%bind entries =
    Or_error.try_with (fun () -> Stdlib.Sys.readdir dir)
    |> Or_error.tag_s
         ~tag:[%message "Cannot read the project directory" ~_:(dir : string)]
  in
  let%bind () =
    if Array.exists entries ~f:(String.is_suffix ~suffix:".qpf")
    then Ok ()
    else
      Or_error.error_s
        [%message
          "Not a Quartus project directory"
            ~_:(dir : string)
            ~looked_for:"a .qpf"
            ~hint:
              "clean only deletes from a directory a project was emitted into, so pass \
               the directory the .qsf, .sdc and .qpf are in"]
  in
  let directories =
    List.filter generated_directories ~f:(fun directory -> exists (dir ^/ directory))
  in
  (* Every part of the job is worked out before anything is deleted, so a refusal over the
     files leaves the directories in place. *)
  let%bind files, kept = if all then files_to_clean ~dir ~force else Ok ([], []) in
  let%map () =
    Or_error.try_with (fun () ->
      List.iter (directories @ files) ~f:(fun entry ->
        Directory_tree.remove (dir ^/ entry)))
  in
  { Clean.removed = List.map directories ~f:(fun directory -> directory ^ "/") @ files
  ; kept
  }
;;

let archive ?(on_output = echo) t ~dir ~project ?output ?(include_output = false) () =
  let open Or_error.Let_syntax in
  let%bind () = check_build_directory t ~dir in
  let qar = Option.value output ~default:(project ^ ".qar") in
  let%map () =
    let output, status =
      run
        ~on_output
        t
        "quartus_sh"
        ([ "--archive"; project; "-output"; qar ]
         @ if include_output then [ "-include_output" ] else [])
        ~dir
    in
    check ~what:"Archiving failed" ~tool:"quartus_sh" ~output ~status ()
  in
  dir ^/ qar
;;

(* ModelSim exits 0 on a testbench that failed to compile or hit $fatal, so the errors come
   from the transcript. *)
let simulation_diagnostics output =
  strip_lines output
  |> List.filter ~f:(fun line ->
    String.is_substring line ~substring:"** Error"
    || String.is_substring line ~substring:"** Fatal")
;;

let simulate ?(on_output = echo) t ~dir ~script =
  let open Or_error.Let_syntax in
  let%bind () = check_build_directory t ~dir in
  let%bind vsim = vsim t in
  let output, status = run_executable ~on_output vsim [ "-c"; "-do"; script ] ~dir in
  let diagnostics = simulation_diagnostics output in
  match status, diagnostics with
  | Ok (), [] -> Ok ()
  | _ ->
    Or_error.error_s
      [%message
        "The simulation failed"
          ~vsim
          ~(script : string)
          ~exit_status:(status : Core_unix.Exit_or_signal.t)
          ~(diagnostics : string list)]
;;

let chain_unreadable output =
  String.is_substring output ~substring:"JTAG chain broken"
  || String.is_substring output ~substring:"Unable to read device chain"
;;

let cables t =
  let pause () = Core_unix.nanosleep 0.5 |> (ignore : float -> unit) in
  let rec go attempts_left =
    let output, status = run t "jtagconfig" [] ~dir:"." in
    (* jtagconfig exits 4 with this message when no cable is plugged in. That means no
       board (not a failure). *)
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
  go 2
;;

(* [cable] and [device_index] override the chain. With neither and a [jtag_idcode], the
   chain is read and the one device with that IDCODE is used. With no IDCODE either, the
   first device on the first cable is used. *)
let jtag_target t ~cable ~device_index ~jtag_idcode =
  match cable, device_index, jtag_idcode with
  | Some cable, Some device_index, _ -> Ok (cable, device_index)
  | _, _, None ->
    Ok (Option.value cable ~default:"1", Option.value device_index ~default:1)
  | _, _, Some jtag_idcode ->
    let open Or_error.Let_syntax in
    let%bind cables = cables t in
    let%map found, (device : Cable.Device.t) = Cable.select cables ~jtag_idcode in
    ( Option.value cable ~default:found.name
    , Option.value device_index ~default:device.index )
;;

let program t ~sof ?cable ?device_index ?jtag_idcode () =
  let open Or_error.Let_syntax in
  let dir = Filename.dirname sof in
  let%bind () = check_build_directory t ~dir in
  let%bind cable, device_index = jtag_target t ~cable ~device_index ~jtag_idcode in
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
    let chain =
      match cables t with
      | Ok [] -> [%message "jtagconfig found no cables"]
      | Ok cables -> [%sexp (cables : Cable.t list)]
      | Error error -> [%message "jtagconfig failed as well" ~_:(error : Error.t)]
    in
    Error (Error.tag_arg error "JTAG chain" chain [%sexp_of: Sexp.t])
;;

let remove_existing_image ~dir image =
  let path = dir ^/ Filename.basename image in
  if exists path then Stdlib.Sys.remove path
;;

(* E.g., for Quartus 18.1 and a DE10-Lite:

   {v
     quartus_cpf -c blinker.sof blinker.pof
   v}

   There is no -d. It names a configuration device, and MAX 10 holds its configuration on
   the FPGA die. Passing the part gives "Error (213035): Configuration device 10M50DAF484 is
   illegal". The legal values are EPCS and EPCQ devices, the Cyclone case in [to_jic]. *)
let to_pof t ~sof ~pof =
  let open Or_error.Let_syntax in
  let dir = Filename.dirname sof in
  let%bind () = check_build_directory t ~dir in
  let%bind () = Or_error.try_with (fun () -> remove_existing_image ~dir pof) in
  let output, status =
    run t "quartus_cpf" [ "-c"; Filename.basename sof; Filename.basename pof ] ~dir
  in
  check ~what:"Conversion to .pof failed" ~tool:"quartus_cpf" ~output ~status ()
;;

(* -d is the serial configuration device holding the image. -s is the FPGA that loads it,
   as the full ordering code in a board's [device]:

   {v
     quartus_cpf -c -d EPCS64 -s EP4CE115F29C7 blinker.sof blinker.jic
   v} *)
let to_jic t ~sof ~jic ~device ~configuration_device =
  let open Or_error.Let_syntax in
  let dir = Filename.dirname sof in
  let%bind () = check_build_directory t ~dir in
  let%bind () = Or_error.try_with (fun () -> remove_existing_image ~dir jic) in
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

let to_configuration_image t ~sof ~configuration_image ~device =
  let base = Filename.chop_extension sof in
  match configuration_image with
  | `Pof ->
    let pof = base ^ ".pof" in
    Or_error.map (to_pof t ~sof ~pof) ~f:(fun () -> pof)
  | `Jic configuration_device ->
    let jic = base ^ ".jic" in
    Or_error.map (to_jic t ~sof ~jic ~device ~configuration_device) ~f:(fun () -> jic)
;;

let flash_operations image =
  match snd (Filename.split_extension image) with
  | Some "pof" -> Ok "P"
  | Some "jic" -> Ok "IPV"
  | _ ->
    Or_error.error_s
      [%message
        "Not a configuration image"
          ~_:(image : string)
          ~expected:"a .pof (MAX 10) or a .jic (an EPCS/EPCQ configuration device)"]
;;

let program_flash ?(on_output = echo) t ~image ?cable ?device_index ?jtag_idcode () =
  let open Or_error.Let_syntax in
  let dir = Filename.dirname image in
  let%bind () = check_build_directory t ~dir in
  let%bind cable, device_index = jtag_target t ~cable ~device_index ~jtag_idcode in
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
