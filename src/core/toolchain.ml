(* toolchain.ml *)
open! Core

type t =
  { root : string
  ; version : string
  }

(* Windows tools emit CRLF even when run from WSL. *)
let strip_lines output = String.split_lines output |> List.map ~f:String.strip

module Cable = struct
  (* Printed in hexadecimal, the way jtagconfig and pgm_parts.txt write one. *)
  module Idcode = struct
    type t = int [@@deriving equal]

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

  (* The top four bits of an IDCODE are the silicon revision. *)
  let same_part a b = a land 0x0FFF_FFFF = b land 0x0FFF_FFFF

  (* An indented line under a cable is a device when it starts with an eight-digit hex
     IDCODE. Anything else there is a diagnostic, e.g. the broken-chain message. *)
  let device_of_line ~index line =
    match String.split line ~on:' ' |> List.filter ~f:(Fn.non String.is_empty) with
    | idcode :: (_ :: _ as rest) when String.length idcode = 8 ->
      Option.map
        (Int.of_string_opt ("0x" ^ idcode))
        ~f:(fun idcode -> { Device.index; idcode; name = String.concat rest ~sep:" " })
    | _ -> None
  ;;

  let parse output =
    (* 1) USB-Blaster [USB-0]
         031050DD   10M50DA(.|ES)/10M50DC
         020B40DD   EP2C35 *)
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
           (* Devices come in chain order and quartus_pgm numbers them from 1, which is
              what [Device.index] is. *)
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

let nios2_tools_directory t =
  let dir = Filename.dirname t.root ^/ "nios2eds" ^/ "bin" in
  Option.some_if (is_directory dir) dir
;;

(* The Quartus Prime Lite installer offers ModelSim as a component and puts it beside the
   quartus directory. The two are separately installable though, so on this machine
   /mnt/c/intelFPGA_lite/18.1 holds Quartus and no ModelSim while /mnt/c/intelFPGA/18.1
   holds ModelSim and no Quartus. Both layouts are searched. *)
let modelsim_names = [ "modelsim_ase"; "modelsim_ae"; "modelsim" ]

(* ASE is a 32-bit build, hence win32aloem on Windows and linuxaloem on Linux. *)
let modelsim_tool_subdirectories = [ "win32aloem"; "linuxaloem"; "win64"; "bin" ]

(* The install beside Quartus first, then the rest newest first, the way [find] takes the
   highest version. A machine can carry several: this one has ModelSim 10.5b under
   /mnt/c/intelFPGA/18.1 and an older one under /mnt/c/altera/13.1, and only the first
   has simulation libraries for a device Quartus 18.1 supports. *)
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
  (* PATH is looked at last. An installer puts every ModelSim it installs on PATH, so on
     a machine with two the first one there is whichever was installed first: here that
     is 10.1d under /mnt/c/altera/13.1, whose libraries have no MAX 10 in them. *)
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

(* The tool runs with the working directory set to [dir] and its arguments left as given,
   because a Windows Quartus under WSL cannot open a /mnt/c path. *)
let shell_command executable args ~dir =
  let command =
    List.map (executable :: args) ~f:Filename.quote |> String.concat ~sep:" "
  in
  Printf.sprintf "cd %s && %s" (Filename.quote dir) command
;;

(* [on_output] is called with each line as it is read, which keeps a compile from being a
   silent long pause. Without it the whole output is read at once. *)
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

(* Quartus writes one db/<project>.<stage>.qmsg per stage and leaves the files from
   stages that do not run this time. Removing them before a flow starts means every
   message read afterwards was written by this run: a stage that dies before writing its
   own file otherwise has the previous run's messages read as its, and an error from a
   compile days ago fails a compile that succeeded. *)
let clear_messages ~dir ~project =
  let db = dir ^/ "db" in
  match Stdlib.Sys.readdir db with
  (* No db/ yet, so nothing to clear. *)
  | exception _ -> ()
  | entries ->
    Array.iter entries ~f:(fun entry ->
      if
        String.is_prefix entry ~prefix:(project ^ ".")
        && String.is_suffix entry ~suffix:".qmsg"
      then Stdlib.Sys.remove (db ^/ entry))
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

let output_files dir = dir ^/ "output_files"
let db dir = dir ^/ "db"

let compile ?(on_output = echo) t ~dir ~project =
  let open Or_error.Let_syntax in
  let%bind () = check_build_directory t ~dir in
  (* The flow runs every stage, so the whole project's messages are this run's. *)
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
  (* The point of returning the report rather than unit: a compile that "worked" still has
     to be checked for timing, resources and warnings nobody has looked at. *)
  Report.of_output_dir ~db_dir:(db dir) ~project (output_files dir)
;;

let at_least_critical messages =
  List.filter messages ~f:(fun (message : Quartus_message.t) ->
    Quartus_message.compare_severity message.severity Critical_warning >= 0)
;;

let stage_qmsg ~dir ~project ~stage = db dir ^/ sprintf "%s.%s.qmsg" project stage

(* Quartus leaves the .qmsg of every stage in place, including the stages after the one
   just run. Those describe a netlist this run has replaced, so a stage clears its own
   file and the files of the stages its output invalidates. *)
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

(* One stage executable, reading back the one .qmsg file it wrote. *)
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
  (* The fitter's report, and its messages, are left as they were: this stage re-analyses
     the placement that is already there. *)
  Report.timing_of_output_dir ~db_dir:(db dir) ~project (output_files dir)
;;

let early_timing_estimate ?on_output t ~dir ~project =
  let open Or_error.Let_syntax in
  (* Quartus 18.1 has no early_timing_estimate flow: "Error (293006): Flow or module
     early_timing_estimate does not exist". The three tools it used to drive are still
     there, and [quartus_fit --early_place] is the placement it ran. *)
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

let seed_line_names = [ "SEED"; "NUM_PARALLEL_PROCESSORS" ]

let with_seed ~qsf ~seed ~processors =
  let kept =
    String.split_lines qsf
    |> List.filter ~f:(fun line ->
      match
        String.split (String.strip line) ~on:' '
        |> List.filter ~f:(Fn.non String.is_empty)
      with
      (* Assignment names are case-insensitive to Quartus. *)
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

(* What Quartus writes into a project directory, as opposed to the project itself. *)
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

(* The slowest clock limits the design, so that is the figure a seed is ranked by. The
   restricted Fmax is preferred where the report gives one, since plain Fmax can exceed
   what the part is rated for. *)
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
  (* Unset, each compile sizes itself to the whole machine, and [jobs] of them at once
     oversubscribe it. *)
  let processors = Int.max 1 (processors_available / jobs) in
  let seed_dir seed = dir ^/ seeds_directory ^/ Printf.sprintf "seed_%d" seed in
  let%bind () =
    Or_error.try_with (fun () ->
      List.iter seeds ~f:(fun seed ->
        let seed_dir = seed_dir seed in
        (* Deleted and recopied without Quartus' output directories, so each seed starts
           with no db/ and needs no [clear_messages]. *)
        Directory_tree.remove seed_dir;
        Directory_tree.copy
          ~src:dir
          ~dst:seed_dir
          ~skip:(seeds_directory :: quartus_output_directories);
        Out_channel.write_all
          (seed_dir ^/ project ^ ".qsf")
          ~data:(with_seed ~qsf ~seed ~processors)))
  in
  (* Each compile writes to a log file. Several children writing to pipes that are read one
     after another block as soon as a pipe fills. *)
  let start seed =
    let command =
      shell_command
        (bin t "quartus_sh")
        [ "--flow"; "compile"; project ]
        ~dir:(seed_dir seed)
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

(* Everything a build leaves in a project directory, as opposed to the project itself.
   [seeds] is one compile per seed, which is the largest of them. *)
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

(* What [clean ~all] deletes beyond the generated directories: the files the manifest
   vouches for, and the manifest itself. A file that has changed is only deleted under
   [force], and anything the manifest never listed is left where it is. *)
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
  (* Nothing is deleted until every part of the job is known, so a refusal over the files
     does not leave the directories already gone. *)
  let directories =
    List.filter generated_directories ~f:(fun directory -> exists (dir ^/ directory))
  in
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

(* ModelSim exits 0 on a testbench that failed to compile or that hit $fatal, so the
   transcript is what says whether the run worked. Lines are prefixed with "# " when they
   come back through a -do script. *)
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

(* [cable] and [device_index] are positions or a name the caller chose, and override what
   the chain says. With neither given and a [jtag_idcode] to look for, the chain is
   enumerated and the one device carrying that IDCODE is used. With no IDCODE either,
   the first device on the first cable is all there is to go on. *)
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
(* quartus_cpf cannot write over a read-only file (Error 210006), and dune leaves every file
   of a target read-only. On MAX 10 the assembler has already written a .pof beside the
   .sof, so converting a bitstream dune built fails without this. Unlinking needs only the
   directory to be writable. *)
let remove_existing_image ~dir image =
  let path = dir ^/ Filename.basename image in
  if exists path then Stdlib.Sys.remove path
;;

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

(* -d is the serial configuration device holding the image, -s the FPGA that loads it.

   Verified against Quartus 18.1 and a DE2-115, which booted the design from its EPCS64
   after a power cycle:

     quartus_cpf -c -d EPCS64 -s EP4CE115F29C7 blinker.sof blinker.jic

   -s takes the full ordering code, which is what a board's [device] holds. *)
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
