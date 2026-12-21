open! Core
open Quartzite

let ok_or_die or_error = Build_flow.ok_or_die or_error

let quartus_root_flag =
  Command.Param.(
    flag
      "-quartus-root"
      (optional string)
      ~doc:"DIR use the Quartus install at DIR instead of looking for one")
;;

let dir_flag =
  Command.Param.(flag "-dir" (required string) ~doc:"DIR the Quartus project directory")
;;

let project_flag =
  Command.Param.(
    flag
      "-project"
      (required string)
      ~doc:"NAME the project, as its .qpf and .qsf name it")
;;

(* [-allow] lists codes allowed with no reason. [-policy] reads a [Message_policy.t] sexp,
   the way to ignore or promote a code or move the severity floor. With both, [-allow] adds
   to the file. With neither nothing is checked. *)
let policy_flag =
  let%map_open.Command allowed =
    flag
      "-allow"
      (optional (Arg_type.comma_separated int))
      ~doc:
        "CODES message codes a warning may carry, comma-separated. Any other warning is \
         a failure"
  and policy_file =
    flag
      "-policy"
      (optional Filename_unix.arg_type)
      ~doc:"FILE a Message_policy.t as a sexp: rules per code, and the severity floor"
  in
  let from_file =
    Option.map policy_file ~f:(fun file ->
      ok_or_die
        (Or_error.tag_s
           (Or_error.try_with (fun () ->
              Sexp.load_sexp_conv_exn file [%of_sexp: Message_policy.t]))
           ~tag:
             [%message
               "Cannot read the message policy"
                 ~file
                 ~hint:
                   "e.g., ((fail_at Critical_warning) (rules (((code 169177) (action \
                    Allow) (because \"AN 447\")))))"]))
  in
  let from_allow =
    Option.map allowed ~f:(fun codes ->
      Message_policy.allow_codes codes ~because:"given on the command line with -allow")
  in
  match from_file, from_allow with
  | None, None -> None
  | file, allow -> Some (Message_policy.combine_all (List.filter_opt [ file; allow ]))
;;

let board_flag =
  Command.Param.(
    flag "-board" (required string) ~doc:"BOARD the board, as [quartzite boards] names it")
;;

let find_toolchain quartus_root = Build_flow.find_toolchain ?hint:quartus_root ()

type gates =
  { meets_timing : bool
  ; fully_constrained : bool
  ; budget : Capacity.t
  ; max_fraction : float option
  ; pins_honoured : bool
  ; board : string option
  ; baseline : string option
  ; save_baseline : string option
  ; tolerance : float
  }

(* Each gate flag applies one assertion from [Report] or [Baseline], and only when given. *)
let gate_flags =
  let%map_open.Command meets_timing =
    flag "-meets-timing" no_arg ~doc:" fail unless every clock closes setup and hold"
  and fully_constrained =
    flag
      "-fully-constrained"
      no_arg
      ~doc:" fail if the timing analyser left any path unanalysed"
  and logic_elements =
    flag "-max-logic-elements" (optional int) ~doc:"N fail above N logic elements"
  and registers = flag "-max-registers" (optional int) ~doc:"N fail above N registers"
  and memory_bits =
    flag "-max-memory-bits" (optional int) ~doc:"N fail above N memory bits"
  and multipliers =
    flag "-max-multipliers" (optional int) ~doc:"N fail above N 9-bit multipliers"
  and pins = flag "-max-pins" (optional int) ~doc:"N fail above N pins"
  and plls = flag "-max-plls" (optional int) ~doc:"N fail above N PLLs"
  and max_fraction =
    flag
      "-max-fraction"
      (optional float)
      ~doc:
        "F fail above fraction F of any resource the fit report gives a total for, e.g., \
         0.9"
  and pins_honoured =
    flag
      "-pins-honoured"
      no_arg
      ~doc:
        " fail unless Quartus placed every pin where -board asked (needs -board). Only \
         the pins the project's .qsf assigns are compared, since a design's top level \
         has no port for a pin it does not use"
  and baseline =
    flag
      "-baseline"
      (optional string)
      ~doc:"FILE compare this build against the figures in FILE and fail on a regression"
  and save_baseline =
    flag "-save-baseline" (optional string) ~doc:"FILE write this build's figures to FILE"
  and tolerance =
    flag
      "-tolerance"
      (optional_with_default Baseline.default_tolerance float)
      ~doc:
        (sprintf
           "F how far a figure may move from the baseline, as a fraction of it (default \
            %.2f)"
           Baseline.default_tolerance)
  in
  let value = Option.value ~default:0 in
  { meets_timing
  ; fully_constrained
  ; budget =
      { Capacity.logic_elements = value logic_elements
      ; registers = value registers
      ; memory_bits = value memory_bits
      ; multipliers = value multipliers
      ; pins = value pins
      ; plls = value plls
      }
  ; max_fraction
  ; pins_honoured
  ; board = None
  ; baseline
  ; save_baseline
  ; tolerance
  }
;;

(* The board's pins that the project's .qsf assigns. A design's top level has no port for a
   pin it does not use, and the .qsf assigns that pin no location, so only the assigned pins
   are compared against the placement. With no .qsf to read, the whole table: [compile]
   wrote its .qsf itself, and [report] checks for one first with [report_qsf]. *)
let pins_to_check (module B : Board_intf.S) ~qsf =
  match qsf with
  | Some file when Stdlib.Sys.file_exists file ->
    let assigned = (ok_or_die (Qsf.load file)).pins in
    List.filter B.Pins.all ~f:(fun pin ->
      List.exists assigned ~f:(fun assigned ->
        String.equal (Pin.name assigned) (Pin.name pin)))
  | Some _ | None -> B.Pins.all
;;

(* The .qsf of a compile that has already run, for [report -pins-honoured]. It is beside
   output_files/, like db/. Without it the whole pin table would be compared, and every pin
   the design leaves off would fail, so a missing or ambiguous .qsf is an error. *)
let report_qsf ~dir ?project () =
  let project_dir = Filename.dirname (String.rstrip dir ~drop:(Char.equal '/')) in
  match project with
  | Some project ->
    let file = project_dir ^/ project ^ ".qsf" in
    if Stdlib.Sys.file_exists file
    then Ok file
    else
      Or_error.error_s
        [%message
          "-pins-honoured needs the project's .qsf, and there is none for -project"
            (file : string)
            ~hint:"the .qsf is in the directory above -dir; check -dir and -project"]
  | None ->
    let found =
      (try Stdlib.Sys.readdir project_dir |> Array.to_list with
       | Sys_error _ -> [])
      |> List.filter ~f:(String.is_suffix ~suffix:".qsf")
      |> List.sort ~compare:String.compare
    in
    (match found with
     | [ file ] -> Ok (project_dir ^/ file)
     | found ->
       Or_error.error_s
         [%message
           "-pins-honoured needs the project's .qsf, and the directory above -dir does \
            not hold exactly one"
             (project_dir : string)
             ~qsf_files:(found : string list)
             ~hint:"pass -project NAME to name the project"])
;;

let apply_gates ?qsf boards gates report =
  let assert_ f = Build_flow.or_die_on_raise f in
  if gates.meets_timing then assert_ (fun () -> Report.assert_meets_timing report);
  if gates.fully_constrained
  then assert_ (fun () -> Report.assert_fully_constrained report);
  if not (Capacity.equal gates.budget Capacity.none)
  then assert_ (fun () -> Report.assert_fits_within report gates.budget);
  Option.iter gates.max_fraction ~f:(fun fraction ->
    assert_ (fun () -> Report.assert_fits_within_fraction report ~fraction));
  if gates.pins_honoured
  then (
    let entry =
      ok_or_die
        (match gates.board with
         | Some board -> Board_entry.find boards board
         | None ->
           Or_error.error_s
             [%message
               "-pins-honoured compares the placement against a board's pin table"
                 ~hint:"pass -board, as [quartzite boards] names it"])
    in
    let module B = (val entry.board) in
    assert_ (fun () -> Report.assert_pins_honoured report (pins_to_check (module B) ~qsf)));
  Option.iter gates.baseline ~f:(fun file ->
    let old_ = ok_or_die (Baseline.load file) in
    let comparison =
      ok_or_die
        (Baseline.diff ~old_ ~new_:(Baseline.of_report report) ~tolerance:gates.tolerance)
    in
    print_string (Baseline.to_string_hum comparison);
    assert_ (fun () -> Baseline.assert_no_regression comparison));
  (* Last, so a build that failed a gate does not become the baseline. *)
  Option.iter gates.save_baseline ~f:(fun file ->
    ok_or_die (Baseline.save (Baseline.of_report report) ~file);
    printf "wrote the baseline to %s\n" file)
;;

let init boards =
  Command.basic
    ~summary:"write a new project for a board, ready to build and program"
    ~readme:(fun () ->
      "The project holds a design, its executable, a simulation test, and a dune rule \
       that runs Quartus. It builds with [dune build], compiles with [dune build \
       @bitstream] and programs with [quartzite program] as written. DIR must be empty \
       or absent.")
    (let%map_open.Command dir = anon ("DIR" %: string)
     and board = board_flag
     and project =
       flag
         "-project"
         (optional string)
         ~doc:"NAME the project name (default: DIR's base name)"
     and quartus_root = quartus_root_flag in
     fun () ->
       let entry = ok_or_die (Board_entry.find boards board) in
       let project =
         ok_or_die
           (match project with
            | Some project ->
              Or_error.map (Skeleton.check_project_name project) ~f:(fun () -> project)
            | None ->
              (* "." has no useful base name until it is resolved. *)
              let resolved = Option.try_with (fun () -> Filename_unix.realpath dir) in
              Skeleton.project_name_of_directory (Option.value resolved ~default:dir))
       in
       let files = Skeleton.files entry ~project in
       ok_or_die (Skeleton.write ~dir files);
       let module B = (val entry.board) in
       printf "wrote %s, a %s project, into %s:\n" project B.name dir;
       List.iter files ~f:(fun (path, _) -> printf "  %s\n" path);
       (match Toolchain.find ?hint:quartus_root () with
        | Error _ ->
          eprintf
            "\n\
             No Quartus install was found. dune build and dune runtest work without one, \
             and dune build @bitstream needs one. quartzite doctor says where it looked.\n"
        | Ok toolchain ->
          (match Toolchain.check_build_directory toolchain ~dir with
           | Ok () -> ()
           | Error error ->
             eprintf
               "\ndune build @bitstream will fail in this directory:\n%s\n"
               (Error.to_string_hum error)));
       printf
         "\n\
          Next:\n\
         \  cd %s\n\
         \  dune build\n\
         \  dune runtest\n\
         \  dune build @bitstream\n\
         \  quartzite program -sof _build/default/quartus/build/output_files/%s.sof\n"
         dir
         project)
;;

let check =
  Command.basic
    ~summary:"run analysis and synthesis alone: no fitter, no timing, no bitstream"
    ~readme:(fun () ->
      "quartus_map catches most RTL and .qsf errors in a fraction of the time a full \
       compile takes. Use [compile] before programming.")
    (let%map_open.Command dir = dir_flag
     and project = project_flag
     and policy = policy_flag
     and quartus_root = quartus_root_flag in
     fun () ->
       let toolchain = find_toolchain quartus_root in
       let (_ : Quartus_message.t list) =
         Build_flow.synthesize toolchain ~dir ~project ~policy
       in
       ())
;;

let gated_board_flag =
  Command.Param.(
    flag
      "-board"
      (optional string)
      ~doc:"BOARD the board the design is for, which -pins-honoured needs")
;;

let compile boards =
  Command.basic
    ~summary:
      "compile, running only the Quartus stages whose inputs changed, and print the \
       report"
    ~readme:(fun () ->
      "Quartus reports which stages are stale, and only those run. With nothing to run, \
       the gates and the policy apply to the report the last compile left. -force runs \
       every stage.\n\n\
       The gate flags are the assertions in [Report], each failing the command with what \
       the assertion says. They apply to the compile that has just run; [report] applies \
       the same ones to a compile already in the directory.")
    (let%map_open.Command dir = dir_flag
     and project = project_flag
     and force =
       flag
         "-force"
         no_arg
         ~doc:" run every stage, even if Quartus reports nothing changed"
     and policy = policy_flag
     and gates = gate_flags
     and board = gated_board_flag
     and quartus_root = quartus_root_flag in
     fun () ->
       let toolchain = find_toolchain quartus_root in
       let report = Build_flow.compile ~force toolchain ~dir ~project ~policy in
       apply_gates ~qsf:(dir ^/ project ^ ".qsf") boards { gates with board } report)
;;

let fit =
  Command.basic
    ~summary:"run the fitter alone: place and route what analysis and synthesis left"
    ~readme:(fun () ->
      "Needs a netlist, so [check] or [compile] must have run since the RTL last \
       changed. Follow it with [sta] for timing and [assemble] for the bitstream.")
    (let%map_open.Command dir = dir_flag
     and project = project_flag
     and policy = policy_flag
     and quartus_root = quartus_root_flag in
     fun () ->
       let toolchain = find_toolchain quartus_root in
       let (_ : Quartus_message.t list) =
         Build_flow.fit toolchain ~dir ~project ~policy
       in
       ())
;;

let sta =
  Command.basic
    ~summary:"re-run timing analysis against a fit that already exists, in seconds"
    ~readme:(fun () ->
      "The .sdc is the only input that can change without the fitter having to run \
       again, so a constraint can be edited and re-analysed in seconds. Quartus does not \
       check this: after an RTL change, the numbers are for the netlist that was placed, \
       and nothing says so. Re-run [compile] instead.")
    (let%map_open.Command dir = dir_flag
     and project = project_flag
     and policy = policy_flag
     and quartus_root = quartus_root_flag in
     fun () ->
       let toolchain = find_toolchain quartus_root in
       let (_ : Report.t) = Build_flow.sta toolchain ~dir ~project ~policy in
       ())
;;

let assemble =
  Command.basic
    ~summary:"run the assembler alone: write the .sof from the fit already there"
    (let%map_open.Command dir = dir_flag
     and project = project_flag
     and policy = policy_flag
     and quartus_root = quartus_root_flag in
     fun () ->
       let toolchain = find_toolchain quartus_root in
       let (_ : Quartus_message.t list) =
         Build_flow.assemble toolchain ~dir ~project ~policy
       in
       ())
;;

let estimate =
  Command.basic
    ~summary:"estimate Fmax without running the fitter"
    ~readme:(fun () ->
      "quartus_map, then quartus_fit --early_place, then quartus_sta. Use it after an \
       RTL change. It skips the full fit, so the time saved grows with the design. The \
       numbers come from a quick placement and no bitstream comes out, so a design close \
       to its target still needs a compile. Quartus 18.1 has no early_timing_estimate \
       flow, so the three tools run separately.")
    (let%map_open.Command dir = dir_flag
     and project = project_flag
     and policy = policy_flag
     and quartus_root = quartus_root_flag in
     fun () ->
       let toolchain = find_toolchain quartus_root in
       let (_ : Report.t) =
         Build_flow.early_timing_estimate toolchain ~dir ~project ~policy
       in
       ())
;;

let sof_flag =
  Command.Param.(flag "-sof" (required string) ~doc:"FILE the bitstream, a .sof")
;;

let cable_flag =
  Command.Param.(
    flag
      "-cable"
      (optional string)
      ~doc:
        "CABLE the cable, by number or name as [quartzite cables] lists it (default: the \
         one the board is on)")
;;

let device_index_flag =
  Command.Param.(
    flag
      "-device-index"
      (optional int)
      ~doc:
        "N the FPGA's position on the JTAG chain (default: where the board's IDCODE was \
         found)")
;;

let programmed_board_flag =
  Command.Param.(
    flag
      "-board"
      (optional string)
      ~doc:"BOARD the board (default: the one whose device the project's .qsf names)")
;;

let words line =
  String.split (String.strip line) ~on:' ' |> List.filter ~f:(Fn.non String.is_empty)
;;

(* A compile writes output_files/PROJECT.sof beside the project's .qsf, and the .qsf names
   the device. [program] and [flash] use this when no -board is given. *)
let board_of_bitstream boards ~sof =
  let open Or_error.Let_syntax in
  let project = Filename.chop_extension (Filename.basename sof) in
  let qsf = Filename.dirname (Filename.dirname sof) ^/ project ^ ".qsf" in
  let hint = "pass -board" in
  let%bind contents =
    Or_error.try_with (fun () -> In_channel.read_all qsf)
    |> Or_error.tag_s
         ~tag:[%message "Cannot tell which board the bitstream is for" ~read:qsf ~hint]
  in
  match
    List.find_map (String.split_lines contents) ~f:(fun line ->
      match words line with
      | [ "set_global_assignment"; "-name"; name; device ]
        when String.Caseless.equal name "DEVICE" -> Some device
      | _ -> None)
  with
  | None -> Or_error.error_s [%message "The .qsf assigns no DEVICE" qsf hint]
  | Some device ->
    (match Board_entry.with_ordering_code boards device with
     | [ entry ] -> Ok entry
     | [] ->
       Or_error.error_s
         [%message "No board in quartzite's list carries this device" device hint]
     | entries ->
       Or_error.error_s
         [%message
           "More than one board carries this device"
             device
             ~boards:(List.map entries ~f:(fun entry -> entry.id) : string list)
             hint])
;;

let program boards =
  Command.basic
    ~summary:"configure the FPGA over JTAG, until the board loses power"
    ~readme:(fun () ->
      "The board's JTAG IDCODE finds it on the chain, so a second cable or a device \
       ahead of the FPGA needs no counting. The board comes from -board, or from the \
       DEVICE line of the .qsf in the directory above the .sof's. -cable and \
       -device-index override the search, for a chain the search cannot resolve.")
    (let%map_open.Command sof = sof_flag
     and board = programmed_board_flag
     and cable = cable_flag
     and device_index = device_index_flag
     and quartus_root = quartus_root_flag in
     fun () ->
       let entry =
         ok_or_die
           (match board with
            | Some board -> Board_entry.find boards board
            | None -> board_of_bitstream boards ~sof)
       in
       let module B = (val entry.board) in
       let toolchain = find_toolchain quartus_root in
       Build_flow.program
         toolchain
         ~sof
         ?cable
         ?device_index
         ~jtag_idcode:B.Device.jtag_idcode
         ())
;;

let flash boards =
  Command.basic
    ~summary:"write a bitstream into configuration flash, so it survives a power cycle"
    ~readme:(fun () ->
      "Converts the .sof into the image the board's device loads at power-up, a .pof on \
       MAX 10 or a .jic on a Cyclone with a serial configuration device, writes it next \
       to the .sof, and programs it. The board comes from -board, or from the DEVICE \
       line of the .qsf in the directory above the .sof's.")
    (let%map_open.Command sof = sof_flag
     and board = programmed_board_flag
     and cable = cable_flag
     and device_index = device_index_flag
     and quartus_root = quartus_root_flag in
     fun () ->
       let entry =
         ok_or_die
           (match board with
            | Some board -> Board_entry.find boards board
            | None -> board_of_bitstream boards ~sof)
       in
       let module B = (val entry.board) in
       let toolchain = find_toolchain quartus_root in
       Build_flow.flash
         toolchain
         ~sof
         ~configuration_image:B.Device.configuration_image
         ~device:B.device
         ?cable
         ?device_index
         ~jtag_idcode:B.Device.jtag_idcode
         ())
;;

let cables =
  Command.basic
    ~summary:"list the cables on the JTAG chain and the device each reaches"
    (let%map_open.Command quartus_root = quartus_root_flag in
     fun () ->
       let toolchain = find_toolchain quartus_root in
       match ok_or_die (Toolchain.cables toolchain) with
       | [] -> print_endline "no cables attached"
       | cables ->
         List.iter cables ~f:(fun cable ->
           print_endline (Toolchain.Cable.to_string_hum cable)))
;;

let terminal =
  Command.basic
    ~summary:"open nios2-terminal on the JTAG UART of the running design"
    ~readme:(fun () ->
      "Sends what you type to a design built with Jtag_uart and prints what it sends \
       back. Ctrl-C or Ctrl-D quits.")
    (let%map_open.Command quartus_root = quartus_root_flag
     and cable =
       flag
         "-cable"
         (optional string)
         ~doc:"CABLE the cable as nios2-terminal names it, e.g., \"USB-Blaster [USB-0]\""
     and quit_after =
       flag "-quit-after" (optional int) ~doc:"SECONDS quit after this many seconds"
     in
     fun () ->
       let toolchain = find_toolchain quartus_root in
       ok_or_die (Jtag_uart.Host.terminal ?cable ?quit_after toolchain ()))
;;

let report boards =
  Command.basic
    ~summary:"print what Quartus reported about a compile that has already run"
    ~readme:(fun () ->
      "With no gate flag this prints the report and exits 0. Each gate flag applies one \
       assertion and exits 1 with what it says, so a build can be failed on timing, on \
       area or on its pin placement without writing a program.\n\n\
       -save-baseline writes the resource figures and the slack per clock to a file to \
       commit beside the design. -baseline compares a later build against that file and \
       fails on a figure that moved further than -tolerance allows, which catches an \
       Fmax that fell while still passing every absolute gate.")
    (let%map_open.Command dir =
       flag "-dir" (required string) ~doc:"DIR the project's output_files directory"
     and project =
       flag
         "-project"
         (optional string)
         ~doc:"NAME whose reports to read, where DIR holds more than one project's"
     and policy = policy_flag
     and gates = gate_flags
     and board = gated_board_flag in
     fun () ->
       (* Messages are in the project's db/, beside output_files/. *)
       let db_dir = Filename.dirname (String.rstrip dir ~drop:(Char.equal '/')) ^/ "db" in
       let db_dir = Option.some_if (Stdlib.Sys.file_exists db_dir) db_dir in
       let report = ok_or_die (Report.of_output_dir ?db_dir ?project dir) in
       print_string
         (Report.to_string_hum
            ~policy:(Option.value policy ~default:Message_policy.empty)
            report);
       Build_flow.assert_allowed report ~policy;
       let qsf =
         (* Without -board, [apply_gates] reports that first. *)
         Option.some_if (gates.pins_honoured && Option.is_some board) ()
         |> Option.map ~f:(fun () -> ok_or_die (report_qsf ~dir ?project ()))
       in
       apply_gates ?qsf boards { gates with board } report)
;;

let sweep =
  Command.basic
    ~summary:"compile once per fitter seed and rank the results by Fmax"
    ~readme:(fun () ->
      "Each seed compiles in DIR/seeds/seed_N, in parallel. The spread of Fmax across \
       seeds shows how close the design is to failing timing. A build that depends on \
       one seed has to record it, with Build_inputs.seed in the design.")
    (let%map_open.Command dir = dir_flag
     and project = project_flag
     and seeds =
       flag
         "-seeds"
         (required (Arg_type.comma_separated int))
         ~doc:"SEEDS the seeds, comma-separated, e.g., 1,2,3,4"
     and jobs =
       flag
         "-jobs"
         (optional int)
         ~doc:"N compiles at once (default: one per processor, at most one per seed)"
     and quartus_root = quartus_root_flag in
     fun () ->
       let toolchain = find_toolchain quartus_root in
       let results =
         ok_or_die (Toolchain.sweep_seeds ?jobs toolchain ~dir ~project ~seeds)
       in
       let show units value =
         Option.value_map value ~default:"-" ~f:(fun value ->
           sprintf "%.3f %s" value units)
       in
       let worst report ~f =
         List.filter_map (Report.timing report) ~f |> List.min_elt ~compare:Float.compare
       in
       printf "%6s  %14s  %13s  %13s\n" "seed" "slowest fmax" "worst setup" "worst hold";
       List.iter results ~f:(fun (seed, report) ->
         printf
           "%6d  %14s  %13s  %13s\n"
           seed
           (show "MHz" (Toolchain.slowest_fmax_mhz report))
           (show "ns" (worst report ~f:(fun timing -> timing.setup_slack_ns)))
           (show "ns" (worst report ~f:(fun timing -> timing.hold_slack_ns))));
       let fmaxes =
         List.filter_map results ~f:(fun (_, r) -> Toolchain.slowest_fmax_mhz r)
       in
       (match
          ( List.min_elt fmaxes ~compare:Float.compare
          , List.max_elt fmaxes ~compare:Float.compare )
        with
        | Some low, Some high ->
          printf "\nFmax spread across seeds: %.3f MHz\n" (high -. low)
        | _ -> ());
       let best, _ = List.hd_exn results in
       printf
         "Each seed's project and compile.log are in %s. To build with seed %d, add \
          [Build_inputs.contribute (Build_inputs.seed %d)] to the design.\n"
         (dir ^/ "seeds")
         best
         best)
;;

let archive =
  Command.basic
    ~summary:"write a .qar of the project, the file you send to someone else"
    ~readme:(fun () ->
      "A quartzite project is generated from OCaml, which a Quartus user cannot open. \
       The archive holds the project files and every source they name. Quartus restores \
       it with Project > Restore Archived Project.")
    (let%map_open.Command dir = dir_flag
     and project = project_flag
     and output =
       flag
         "-output"
         (optional string)
         ~doc:"FILE the archive, relative to DIR (default: PROJECT.qar)"
     and include_output =
       flag
         "-include-output"
         no_arg
         ~doc:
           " archive the compilation database and the output files too, to reproduce one \
            compile and not only the design"
     and quartus_root = quartus_root_flag in
     fun () ->
       let toolchain = find_toolchain quartus_root in
       let qar =
         ok_or_die (Toolchain.archive toolchain ~dir ~project ?output ~include_output ())
       in
       printf "wrote %s\n" qar)
;;

let simulate =
  Command.basic
    ~summary:"run a generated ModelSim testbench against the Verilog Quartus compiles"
    ~readme:(fun () ->
      "Cyclesim models no vendor primitive, so a design containing a PLL or an \
       instantiated memory simulates there as something other than what the fitter \
       places. ModelSim-Intel has Intel's own models of both. This runs vsim over the \
       .do script and testbench a design's test emitted with Vendor_sim.emit.\n\n\
       ModelSim is a separate component of the Quartus Prime Lite installer. It may be \
       missing, and it can be installed apart from the Quartus found.")
    (let%map_open.Command dir = dir_flag
     and project = project_flag
     and script =
       flag
         "-script"
         (optional string)
         ~doc:"FILE the .do script, relative to DIR (default: PROJECT.do)"
     and quartus_root = quartus_root_flag in
     fun () ->
       let toolchain = find_toolchain quartus_root in
       let script = Option.value script ~default:(project ^ ".do") in
       ok_or_die (Toolchain.simulate toolchain ~dir ~script);
       printf "%s finished\n" script)
;;

let clean =
  Command.basic
    ~summary:"delete what a build left in a project directory"
    ~readme:(fun () ->
      "Removes db/, incremental_db/, output_files/, qdb/, greybox_tmp/, simulation/ and \
       seeds/, and leaves the generated project files so the next compile needs no \
       re-emit. -all removes those as well.\n\n\
       The manifest quartzite writes beside the generated files lists them, so a file \
       edited since, and any file quartzite never wrote, is kept and reported. -force \
       deletes an edited file too, and is the only way to use -all in a directory with \
       no manifest. A directory with no .qpf in it is refused.")
    (let%map_open.Command dir = dir_flag
     and all =
       flag
         "-all"
         no_arg
         ~doc:
           " delete the generated project files as well: .qsf, .sdc, .qpf, .v and \
            anything the design contributed"
     and force =
       flag "-force" no_arg ~doc:" delete files that have changed since they were written"
     in
     fun () ->
       let result = ok_or_die (Toolchain.clean ~dir ~all ~force) in
       print_string (Toolchain.Clean.to_string_hum result))
;;

let boards_command boards =
  Command.basic
    ~summary:"list the boards quartzite supports"
    (Command.Param.return (fun () ->
       List.map boards ~f:Board_info.summary |> String.concat ~sep:"\n" |> print_string))
;;

let pins boards =
  Command.basic
    ~summary:"print a board's pin table, as the generated .qsf assigns it"
    ~readme:(fun () ->
      "-check compares the table against the location and IO_STANDARD assignments in a \
       .qsf, such as the board vendor's reference project, prints one line per pin that \
       differs, and exits 1 if any does. A pin the .qsf assigns and the table leaves out \
       is counted and not a failure, since a board declares only the pins its \
       peripherals use.")
    (let%map_open.Command board = board_flag
     and reference =
       flag
         "-check"
         (optional string)
         ~doc:"FILE compare the table against the pin assignments in FILE, a .qsf"
     in
     fun () ->
       let entry = ok_or_die (Board_entry.find boards board) in
       match reference with
       | None -> print_string (Board_info.pin_table entry)
       | Some file ->
         let module B = (val entry.board) in
         let qsf = ok_or_die (Qsf.load file) in
         let missing, differences =
           List.partition_tf (Qsf.diff qsf B.Pins.all) ~f:(function
             | Missing_from_board _ -> true
             | _ -> false)
         in
         List.iter differences ~f:(fun difference ->
           print_s [%sexp (difference : Qsf.Difference.t)]);
         eprintf "%s" (Import_qsf.summary ~source:file qsf);
         printf
           "%d differences in %s's %d pins. The .qsf assigns %d more.\n"
           (List.length differences)
           entry.id
           (List.length B.Pins.all)
           (List.length missing);
         if not (List.is_empty differences) then Stdlib.exit 1)
;;

let import_qsf =
  Command.basic
    ~summary:"write a board's pins.ml from the pin assignments in a .qsf"
    ~readme:(fun () ->
      "Prints OCaml to standard output: one value per port, built with Pin.bus or \
       Pin.scalar, with the I/O standard FILE gives it. Grouping the ports into \
       switches, keys, LEDs and peripherals is left to you. A summary of what FILE held, \
       and what was ignored, goes to standard error.")
    (let%map_open.Command file = anon ("FILE" %: string) in
     fun () ->
       let qsf = ok_or_die (Qsf.load file) in
       print_string (Import_qsf.to_ocaml ~source:file qsf);
       eprintf "%s" (Import_qsf.summary ~source:file qsf))
;;

let doctor boards =
  Command.basic
    ~summary:"print what quartzite found: Quartus, the build directory, the JTAG chain"
    (let%map_open.Command dir =
       flag
         "-dir"
         (optional_with_default "." string)
         ~doc:"DIR the directory a build would run in (default: the current one)"
     and quartus_root = quartus_root_flag in
     fun () -> if not (Doctor.run boards ?quartus_root ~dir ()) then Stdlib.exit 1)
;;

let command boards =
  Command.group
    ~summary:"Build, program and inspect Intel FPGA boards for Hardcaml designs"
    [ "init", init boards
    ; "check", check
    ; "compile", compile boards
    ; "estimate", estimate
    ; "fit", fit
    ; "sta", sta
    ; "assemble", assemble
    ; "program", program boards
    ; "flash", flash boards
    ; "cables", cables
    ; "terminal", terminal
    ; "report", report boards
    ; "sweep", sweep
    ; "simulate", simulate
    ; "archive", archive
    ; "clean", clean
    ; "boards", boards_command boards
    ; "pins", pins boards
    ; "import-qsf", import_qsf
    ; "doctor", doctor boards
    ]
;;
