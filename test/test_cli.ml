open! Core
open Quartzite
open Quartzite_cli
module De10_lite = Quartzite_de10_lite.De10_lite

let de10_lite : Board_entry.t =
  { id = "de10_lite"
  ; library = "quartzite.de10_lite"
  ; module_path = "Quartzite_de10_lite.De10_lite"
  ; board = (module De10_lite)
  }
;;

let de2_115 : Board_entry.t =
  { id = "de2_115"
  ; library = "quartzite.de2_115"
  ; module_path = "Quartzite_de2_115.De2_115"
  ; board = (module Quartzite_de2_115.De2_115)
  }
;;

let boards = [ de10_lite; de2_115 ]

let%expect_test "boards" =
  print_string (Board_info.summary de10_lite);
  print_string (Board_info.summary de2_115);
  [%expect
    {|
    de10_lite: DE10-Lite
      device       10M50DAF484C7G, MAX 10
      counts       10 switches, 2 keys, 10 LEDs, 6 seven-segment displays
      clocks       clk50 50 MHz on clock_50 (primary), clk50_2 50 MHz on clock2_50, adc_clk 10 MHz on clock_adc_10
      peripherals  gpio, vga, sdram, accelerometer, arduino_io, arduino_reset_n
      flash image  .pof, into the FPGA's own flash
      library      quartzite.de10_lite, module Quartzite_de10_lite.De10_lite
    de2_115: DE2-115
      device       EP4CE115F29C7, Cyclone IV E
      counts       18 switches, 4 keys, 18 LEDs, 8 seven-segment displays
      clocks       clk50 50 MHz on clock_50 (primary), clk50_2 50 MHz on clock2_50, clk50_3 50 MHz on clock3_50
      peripherals  green_leds, gpio, vga, sram, sdram
      flash image  .jic, into an external EPCS64
      library      quartzite.de2_115, module Quartzite_de2_115.De2_115
    |}]
;;

let%expect_test "boards on the JTAG chain, found by IDCODE" =
  let show idcode =
    Board_entry.with_jtag_idcode boards idcode
    |> List.map ~f:(fun (entry : Board_entry.t) -> entry.id)
    |> printf !"0x%08X  %{sexp: string list}\n" idcode
  in
  show 0x031050DD;
  show 0x020F70DD;
  show 0x131050DD;
  show 0x020F30DD;
  [%expect
    {|
    0x031050DD  (de10_lite)
    0x020F70DD  (de2_115)
    0x131050DD  (de10_lite)
    0x020F30DD  ()
    |}]
;;

let%expect_test "pins, the first rows" =
  Board_info.pin_table de10_lite
  |> String.split_lines
  |> (fun lines -> List.take lines 10)
  |> List.iter ~f:print_endline;
  [%expect
    {|
    DE10-Lite pins (10M50DAF484C7G, 185 assigned)

    core
      port             location  I/O standard           bank
      clock_50         PIN_P11   3.3-V LVTTL            3
      clock2_50        PIN_N14   3.3-V LVTTL            6
      clock_adc_10     PIN_N5    3.3-V LVTTL            2
      sw[0]            PIN_C10   3.3-V LVTTL            7
      sw[1]            PIN_C11   3.3-V LVTTL            7
      sw[2]            PIN_D12   3.3-V LVTTL            7
    |}]
;;

let%expect_test "the pin table lists every assigned pin once, with its bank" =
  let table = Board_info.pin_table de10_lite |> String.split_lines in
  List.iter De10_lite.Pins.all ~f:(fun pin ->
    let rows =
      List.filter table ~f:(fun line ->
        match String.split (String.strip line) ~on:' ' with
        | name :: _ -> String.equal name (Pin.name pin)
        | [] -> false)
    in
    match rows with
    | [ row ] ->
      if String.is_suffix row ~suffix:"-"
      then print_s [%message "No bank for a pin the device has a map for" row]
    | rows ->
      print_s [%message "Expected one row" ~pin:(Pin.name pin) (rows : string list)]);
  [%expect
    {|
    ("Expected one row" (pin arduino_reset_n)
     (rows
      (arduino_reset_n "  arduino_reset_n  PIN_F16   3.3-V LVTTL            7")))
    |}]
;;

let%expect_test "finding a board" =
  let ids entries = List.map entries ~f:(fun (entry : Board_entry.t) -> entry.id) in
  print_s
    [%sexp
      (Board_entry.find boards "de2_115" |> Or_error.map ~f:(fun e -> e.id)
       : string Or_error.t)];
  print_s
    [%sexp (ids (Board_entry.with_ordering_code boards "10m50daf484c7g") : string list)];
  print_s
    [%sexp (ids (Board_entry.with_ordering_code boards "10M50DAF484C8G") : string list)];
  [%expect
    {|
    (Ok de2_115)
    (de10_lite)
    ()
    |}]
;;

let%expect_test "project names" =
  List.iter
    [ "blinker"; "my_design2"; "Blinker"; "2fast"; "has-dash"; ""; "main"; "quartzite_x" ]
    ~f:(fun name ->
      printf !"%S: %{sexp: unit Or_error.t}\n" name (Skeleton.check_project_name name));
  List.iter
    [ "/mnt/c/work/My-Design"; "traffic_light/"; "/mnt/c/work/7seg" ]
    ~f:(fun dir ->
      printf
        !"%s -> %{sexp: string Or_error.t}\n"
        dir
        (Skeleton.project_name_of_directory dir));
  [%expect
    {|
    "blinker": (Ok ())
    "my_design2": (Ok ())
    "Blinker": (Error
     ("A project name has to be a lowercase OCaml module name" Blinker
      (expected
       "a lowercase letter, then lowercase letters, digits and underscores")
      (hint "pass -project NAME")))
    "2fast": (Error
     ("A project name has to be a lowercase OCaml module name" 2fast
      (expected
       "a lowercase letter, then lowercase letters, digits and underscores")
      (hint "pass -project NAME")))
    "has-dash": (Error
     ("A project name has to be a lowercase OCaml module name" has-dash
      (expected
       "a lowercase letter, then lowercase letters, digits and underscores")
      (hint "pass -project NAME")))
    "": (Error
     ("A project name has to be a lowercase OCaml module name" ""
      (expected
       "a lowercase letter, then lowercase letters, digits and underscores")
      (hint "pass -project NAME")))
    "main": (Error
     ("That project name collides with a library the project uses" main
      (hint "pass -project NAME")))
    "quartzite_x": (Error
     ("That project name collides with a library the project uses" quartzite_x
      (hint "pass -project NAME")))
    /mnt/c/work/My-Design -> (Ok my_design)
    traffic_light/ -> (Ok traffic_light)
    /mnt/c/work/7seg -> (Error
     ("A project name has to be a lowercase OCaml module name" 7seg
      (expected
       "a lowercase letter, then lowercase letters, digits and underscores")
      (hint "pass -project NAME")))
    |}]
;;

let%expect_test "init writes these files, and every placeholder is filled" =
  let files = Skeleton.files de10_lite ~project:"traffic_light" in
  List.iter files ~f:(fun (path, _) -> print_endline path);
  List.Assoc.find_exn files "quartus/dune" ~equal:String.equal
  |> String.split_lines
  |> List.filter ~f:(fun line -> String.is_substring line ~substring:"traffic_light")
  |> List.iter ~f:print_endline;
  List.Assoc.find_exn files "traffic_light.ml" ~equal:String.equal
  |> String.split_lines
  |> List.filter ~f:(fun line -> String.is_substring line ~substring:"Design.Make")
  |> List.iter ~f:print_endline;
  [%expect
    {|
    dune-project
    dune
    traffic_light.ml
    main.ml
    test/dune
    test/test_traffic_light.ml
    quartus/dune
    .gitignore
    README.md
    ;   quartzite program -sof _build/default/quartus/build/output_files/traffic_light.sof
      (run ../main.exe -emit-project build -project traffic_light -compile)))
    module Board = Design.Make (Quartzite_de10_lite.De10_lite)
    |}]
;;

let%expect_test "init refuses a directory that has files in it" =
  let dir = Core_unix.mkdtemp "init" in
  Out_channel.write_all (dir ^/ "precious.ml") ~data:"";
  (match Skeleton.write ~dir [ "precious.ml", "overwritten" ] with
   | Ok () -> print_endline "wrote into a non-empty directory"
   | Error error ->
     print_s
       [%sexp
         (Error.to_string_hum error |> String.is_substring ~substring:"already has files"
          : bool)]);
  printf "%S\n" (In_channel.read_all (dir ^/ "precious.ml"));
  Stdlib.Sys.remove (dir ^/ "precious.ml");
  Core_unix.rmdir dir;
  [%expect
    {|
    true
    ""
    |}]
;;

let%expect_test "the host doctor describes" =
  let show osrelease wsl_distro =
    print_endline (Doctor.describe_host ~osrelease ~wsl_distro)
  in
  show (Some "6.18.33.2-microsoft-standard-WSL2\n") (Some "Ubuntu");
  show (Some "4.4.0-19041-Microsoft") None;
  show (Some "6.8.0-45-generic") None;
  show None None;
  [%expect
    {|
    WSL 2 (Ubuntu), kernel 6.18.33.2-microsoft-standard-WSL2
    WSL 1, kernel 4.4.0-19041-Microsoft
    Linux, kernel 6.8.0-45-generic
    Linux
    |}]
;;

let%expect_test "the .qsf a seed compiles" =
  let qsf =
    "set_global_assignment -name DEVICE 10M50DAF484C7G\n\
     set_global_assignment -name seed 7\n\
     set_global_assignment -name NUM_PARALLEL_PROCESSORS ALL\n\
     set_location_assignment PIN_P11 -to clock_50\n"
  in
  print_string (Toolchain.with_seed ~qsf ~seed:3 ~processors:2);
  [%expect
    {|
    set_global_assignment -name DEVICE 10M50DAF484C7G
    set_location_assignment PIN_P11 -to clock_50

    # Seed sweep
    set_global_assignment -name SEED 3
    set_global_assignment -name NUM_PARALLEL_PROCESSORS 2
    |}]
;;

let%expect_test "a seed recorded in the design" =
  List.iter
    (Build_inputs.assignments (Build_inputs.seed 3))
    ~f:(fun (name, value) -> print_endline (Build_inputs.qsf_line ~name ~value));
  [%expect {| set_global_assignment -name SEED 3 |}]
;;

let%expect_test "seeds are ranked by the slowest clock's Fmax" =
  let report =
    Report.of_strings
      ~timing:(In_channel.read_all "reference/blinker.sta.rpt")
      ~fitter:(In_channel.read_all "reference/blinker.fit.rpt")
      ()
    |> ok_exn
  in
  print_s [%sexp (Toolchain.slowest_fmax_mhz report : float option)];
  [%expect {| (218.25) |}]
;;

let%expect_test "a sweep refuses no seeds and a repeated seed before compiling anything" =
  (match Toolchain.find () with
   | Error _ -> ()
   | Ok toolchain ->
     List.iter
       [ []; [ 1; 2; 1 ] ]
       ~f:(fun seeds ->
         match
           Toolchain.sweep_seeds toolchain ~dir:"." ~project:"nothing_here" ~seeds
         with
         | Ok _ -> print_s [%message "Swept" (seeds : int list)]
         | Error error ->
           let message = Error.to_string_hum error in
           if not (String.is_substring message ~substring:"seed")
           then print_s [%message "Error does not mention the seeds" message]));
  [%expect {| |}]
;;

let%expect_test "a disallowed warning reads the same from a report and from messages" =
  let unexpected : Quartus_message.t =
    { severity = Critical_warning
    ; code = 169026
    ; symbol = "WFIOMGR_FITTER_CANNOT_PLACE_PERIPHERY"
    ; tool = "Fitter"
    ; text = "The Fitter cannot place 2 periphery component(s)"
    }
  in
  let complaint f =
    match f () with
    | () -> "allowed"
    | exception exn -> Exn.to_string exn
  in
  let from_messages policy =
    complaint (fun () -> Report.assert_messages_allowed [ unexpected ] ~policy)
  in
  let from_report policy =
    let dir = Core_unix.mkdtemp "allow" in
    let db = dir ^/ "db" in
    Core_unix.mkdir db;
    List.iter [ ".sta.rpt"; ".fit.rpt" ] ~f:(fun extension ->
      Out_channel.write_all
        (dir ^/ "p" ^ extension)
        ~data:(In_channel.read_all ("reference/blinker" ^ extension)));
    Out_channel.write_all
      (db ^/ "p.fit.qmsg")
      ~data:
        (sprintf
           {|{ "Critical Warning" "%s" "" "%s" { } { } 0 %d "" 0 0 "%s" 0 -1 1 ""}|}
           unexpected.symbol
           unexpected.text
           unexpected.code
           unexpected.tool);
    let report = Report.of_output_dir ~db_dir:db ~project:"p" dir |> ok_exn in
    let complaint =
      complaint (fun () -> Report.assert_no_unexpected_messages report ~policy)
    in
    ignore (Stdlib.Sys.command ("rm -rf " ^ Filename.quote dir) : int);
    complaint
  in
  List.iter
    [ Message_policy.empty
    ; Message_policy.allow_codes [ 169026 ] ~because:"the case being tested"
    ]
    ~f:(fun policy ->
      let from_report = from_report policy
      and from_messages = from_messages policy in
      printf
        !"allowed %{sexp: int list}: "
        (List.map policy.rules ~f:(fun rule -> rule.code));
      if String.equal from_report from_messages
      then print_endline from_report
      else print_s [%message "Two wordings" from_report from_messages]);
  [%expect
    {|
    allowed (): ("Quartus produced messages the policy fails on"
      (((message
          ((severity Critical_warning) (code 169026)
            (symbol WFIOMGR_FITTER_CANNOT_PLACE_PERIPHERY) (tool Fitter)
            (text "The Fitter cannot place 2 periphery component(s)")))))
      (codes (169026))
      (hint
        "look each code up in Intel's message list, then either fix the design or add a [Message_policy.allow] rule for it saying why it is acceptable"))
    allowed (169026): allowed
    |}]
;;

let quartzite args =
  let stderr_file = Filename_unix.temp_file "quartzite" ".err" in
  let status =
    Stdlib.Sys.command
      (String.concat
         ~sep:" "
         (("../bin/main.exe" :: List.map args ~f:Filename.quote)
          @ [ ">"; "/dev/null"; "2>"; stderr_file ]))
  in
  let complaint = In_channel.read_all stderr_file in
  Stdlib.Sys.remove stderr_file;
  status, complaint
;;

let run_gate ?(lines = 100) args =
  let status, complaint =
    quartzite ([ "report"; "-dir"; "reference"; "-project"; "blinker" ] @ args)
  in
  printf "exit %d  %s\n" status (String.concat ~sep:" " args);
  let complaint = String.split_lines complaint in
  List.take complaint lines |> List.iter ~f:(fun line -> print_endline ("  " ^ line));
  if List.length complaint > lines
  then printf "  ... and %d more lines\n" (List.length complaint - lines)
;;

let%expect_test "each gate flag passes or fails the command on its own assertion" =
  run_gate [ "-meets-timing"; "-fully-constrained" ];
  run_gate [ "-max-logic-elements"; "200"; "-max-fraction"; "0.9" ];
  run_gate [ "-max-logic-elements"; "100" ];
  run_gate [ "-max-fraction"; "0.001" ];
  run_gate ~lines:3 [ "-pins-honoured"; "-board"; "de2_115" ];
  run_gate [ "-pins-honoured" ];
  [%expect
    {|
    exit 0  -meets-timing -fully-constrained
    exit 0  -max-logic-elements 200 -max-fraction 0.9
    exit 1  -max-logic-elements 100
      ("Design does not fit within budget" (("logic elements" 113 100)))
    exit 1  -max-fraction 0.001
      ("Design uses more of the part than allowed"
       (allowed "0.1% of each resource")
       (("logic elements" 113 49760) (pins 73 360)))
    exit 1  -pins-honoured -board de2_115
      ("-pins-honoured needs the project's .qsf, and there is none for -project"
       (file ./blinker.qsf)
       (hint "the .qsf is in the directory above -dir; check -dir and -project"))
    exit 1  -pins-honoured
      ("-pins-honoured compares the placement against a board's pin table"
       (hint "pass -board, as [quartzite boards] names it"))
    |}]
;;

let%expect_test "[-pins-honoured] compares only the pins the project's .qsf assigns" =
  (* The blinker's compile has no GPIO header. *)
  let project = Core_unix.mkdtemp "pins" in
  let output_files = project ^/ "output_files" in
  Core_unix.mkdir output_files;
  List.iter [ ".sta.rpt"; ".fit.rpt"; ".pin" ] ~f:(fun extension ->
    Out_channel.write_all
      (output_files ^/ "p" ^ extension)
      ~data:(In_channel.read_all ("reference/blinker" ^ extension)));
  let run ?(project_flag = [ "-project"; "p" ]) ?(lines = 1) what =
    let status, complaint =
      quartzite
        ([ "report"; "-dir"; output_files ]
         @ project_flag
         @ [ "-pins-honoured"; "-board"; "de10_lite" ])
    in
    printf "exit %d  %s\n" status what;
    (* The temporary directory's name changes from run to run. *)
    String.substr_replace_all complaint ~pattern:project ~with_:"PROJECT"
    |> String.split_lines
    |> fun complaint ->
    List.take complaint lines |> List.iter ~f:(fun line -> print_endline ("  " ^ line))
  in
  run ~lines:2 "no .qsf for -project";
  (* Two .qsf files and no -project: which project is meant is ambiguous. *)
  List.iter [ "a.qsf"; "b.qsf" ] ~f:(fun file ->
    Out_channel.write_all (project ^/ file) ~data:"");
  run ~project_flag:[] ~lines:4 "two .qsf files and no -project";
  List.iter [ "a.qsf"; "b.qsf" ] ~f:(fun file -> Stdlib.Sys.remove (project ^/ file));
  let module Constraints = Constraints.Make (Quartzite_de10_lite.De10_lite) in
  (* The blinker's compile predates the header, the VGA pins and the SDRAM pins. *)
  let newer = List.map Quartzite_de10_lite.Pins.(gpio @ vga @ sdram) ~f:Pin.name in
  Out_channel.write_all
    (project ^/ "p.qsf")
    ~data:
      (Constraints.qsf
         ~build_inputs:(Build_inputs.leave_pins_off newer)
         ~project:"p"
         ~top:"top"
         ());
  run "a .qsf without the header, VGA or SDRAM";
  List.iter [ ".sta.rpt"; ".fit.rpt"; ".pin" ] ~f:(fun extension ->
    Stdlib.Sys.remove (output_files ^/ "p" ^ extension));
  Core_unix.rmdir output_files;
  Stdlib.Sys.remove (project ^/ "p.qsf");
  Core_unix.rmdir project;
  [%expect
    {|
    exit 1  no .qsf for -project
      ("-pins-honoured needs the project's .qsf, and there is none for -project"
       (file PROJECT/p.qsf)
    exit 1  two .qsf files and no -project
      ("-pins-honoured needs the project's .qsf, and the directory above -dir does not hold exactly one"
       (project_dir PROJECT) (qsf_files (a.qsf b.qsf))
       (hint "pass -project NAME to name the project"))
    exit 1  a .qsf without the header, VGA or SDRAM
      ("Quartus did not honour every pin assignment"
    |}]
;;

let%expect_test "pins -check" =
  List.iter [ "de2_115"; "de10_lite" ] ~f:(fun board ->
    let status, _ =
      quartzite [ "pins"; "-board"; board; "-check"; "reference/de2_115.qsf" ]
    in
    printf "exit %d  %s\n" status board);
  [%expect
    {|
    exit 0  de2_115
    exit 1  de10_lite
    |}]
;;

let%expect_test "the timing gates on a compile with nothing analysed" =
  let dir = Core_unix.mkdtemp "gate" in
  let copy name ~to_ =
    Out_channel.write_all (dir ^/ to_) ~data:(In_channel.read_all ("reference" ^/ name))
  in
  copy "unanalysed.sta.rpt" ~to_:"p.sta.rpt";
  copy "blinker.fit.rpt" ~to_:"p.fit.rpt";
  List.iter [ [ "-meets-timing" ]; [ "-fully-constrained" ] ] ~f:(fun args ->
    let status, complaint =
      quartzite ([ "report"; "-dir"; dir; "-project"; "p" ] @ args)
    in
    printf "exit %d  %s\n" status (String.concat ~sep:" " args);
    List.take (String.split_lines complaint) 1
    |> List.iter ~f:(fun line -> print_endline ("  " ^ line)));
  List.iter [ "p.sta.rpt"; "p.fit.rpt" ] ~f:(fun file -> Stdlib.Sys.remove (dir ^/ file));
  Core_unix.rmdir dir;
  [%expect
    {|
    exit 1  -meets-timing
      ("The timing report has no clocks in it, so nothing was analysed"
    exit 1  -fully-constrained
      ("The timing analyser left part of the design unconstrained"
    |}]
;;

let%expect_test "a baseline written by the command line, and compared against" =
  let dir = Core_unix.mkdtemp "baseline" in
  let file = dir ^/ "blinker.baseline" in
  let report args =
    quartzite ([ "report"; "-dir"; "reference"; "-project"; "blinker" ] @ args)
  in
  let status, _ = report [ "-save-baseline"; file ] in
  printf "wrote: exit %d\n" status;
  let status, _ = report [ "-baseline"; file ] in
  printf "against itself: exit %d\n" status;
  let lowered =
    In_channel.read_all file
    |> String.substr_replace_all ~pattern:"used 113" ~with_:"used 90"
  in
  Out_channel.write_all file ~data:lowered;
  let status, complaint = report [ "-baseline"; file ] in
  printf "after the design grew: exit %d\n" status;
  print_endline (List.hd_exn (String.split_lines complaint));
  Stdlib.Sys.remove file;
  Core_unix.rmdir dir;
  [%expect
    {|
    wrote: exit 0
    against itself: exit 0
    after the design grew: exit 1
    ("The build moved further from the baseline than the tolerance allows"
    |}]
;;

let%expect_test "emit lists every file it wrote, contributed files included" =
  let module Project = Project.Make (De10_lite) in
  let module Generator = Rtl_generator.Make (De10_lite) in
  let dir = Core_unix.mkdtemp "emit" in
  let build_inputs =
    Project.emit
      (fun _scope i ->
         Build_inputs.contribute
           (Build_inputs.generated_file ~name:"ip/rom.mif" ~contents:"DEPTH = 1;\n");
         { Generator.User_application.empty_output with leds = i.switches })
      ~dir
      ~project:"p"
      ~quartus_version:"18.1.0"
  in
  let listed = Project.emitted_files ~project:"p" build_inputs in
  List.iter listed ~f:print_endline;
  List.iter listed ~f:(fun file ->
    if not (Stdlib.Sys.file_exists (dir ^/ file))
    then print_s [%message "Listed a file emit did not write" file]);
  ignore (Stdlib.Sys.command ("rm -rf " ^ Filename.quote dir) : int);
  [%expect
    {|
    de10_lite_top.v
    p.qsf
    p.sdc
    p.qpf
    ip/rom.mif
    de10_lite_top_pads.v
    quartzite-manifest.txt
    |}]
;;

let%expect_test
    "[quartzite version] prints the version in dune-project, after the OCaml and \
     Hardcaml versions"
  =
  let output_file = Filename_unix.temp_file "quartzite" ".out" in
  let status =
    Stdlib.Sys.command
      (sprintf "../bin/main.exe version > %s" (Filename.quote output_file))
  in
  let lines = In_channel.read_lines output_file in
  Stdlib.Sys.remove output_file;
  let declared =
    In_channel.read_lines "../dune-project"
    |> List.find_map ~f:(fun line ->
      String.chop_prefix line ~prefix:"(version "
      |> Option.bind ~f:(String.chop_suffix ~suffix:")")
      |> Option.map ~f:(String.chop_prefix_if_exists ~prefix:"v"))
  in
  let starts_with prefix = List.exists lines ~f:(String.is_prefix ~prefix) in
  print_s
    [%message
      ""
        (status : int)
        ~version_is_last_line:
          (Option.equal String.equal (List.last lines) declared : bool)
        ~names_ocaml:(starts_with "ocaml " : bool)
        ~names_hardcaml:(starts_with "hardcaml " : bool)];
  [%expect
    {|
    ((status 0) (version_is_last_line true) (names_ocaml true)
     (names_hardcaml true))
    |}]
;;
