(* test_cli.ml *)

(* The parts of the command line that need no Quartus and no board: what [boards] and
   [pins] print, what [init] writes, the host [doctor] describes, the .qsf a seed sweep
   compiles, and the gates [report] applies to the committed reference reports. The gates
   are run by executing the command line itself, since the exit code is the thing being
   tested. *)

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
      peripherals  none
      flash image  .pof, into the FPGA's own flash
      library      quartzite.de10_lite, module Quartzite_de10_lite.De10_lite
    de2_115: DE2-115
      device       EP4CE115F29C7, Cyclone IV E
      counts       18 switches, 4 keys, 18 LEDs, 8 seven-segment displays
      clocks       clk50 50 MHz on clock_50 (primary), clk50_2 50 MHz on clock2_50, clk50_3 50 MHz on clock3_50
      peripherals  green_leds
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
  (* What jtagconfig reported on a real DE10-Lite and a real DE2-115. The second is named
     "10CL120(Y|Z)/EP3C120/..", which is why the name is not what gets matched. *)
  show 0x031050DD;
  show 0x020F70DD;
  (* The same 10M50 part, a later silicon revision. *)
  show 0x131050DD;
  (* A 10CL025, which no board here carries. *)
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
    DE10-Lite pins (10M50DAF484C7G, 73 assigned)

    core
      port          location  I/O standard           bank
      clock_50      PIN_P11   3.3-V LVTTL            3
      clock2_50     PIN_N14   3.3-V LVTTL            6
      clock_adc_10  PIN_N5    3.3-V LVTTL            2
      sw[0]         PIN_C10   3.3-V LVTTL            7
      sw[1]         PIN_C11   3.3-V LVTTL            7
      sw[2]         PIN_D12   3.3-V LVTTL            7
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
  [%expect {| |}]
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
  (* The rule a user reads first, filled in. *)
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

(* [quartzite compile] and [quartzite report] have a whole [Report.t] to judge.
   [quartzite check] runs quartus_map, which writes no .sta.rpt or .fit.rpt, so it has
   only the message list. Both go through the same function, so a code that is not in the
   allowlist reads the same either way, hint included. *)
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

(* The gates are assertions [Report] and [Baseline] already carry, so what is tested here
   is the command line: that each flag reaches its assertion, and that a build that fails
   one exits non-zero rather than printing a line in the middle of a report. The reference
   reports are a blinker that passes all four gates. *)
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
  run_gate
    [ "-meets-timing"; "-fully-constrained"; "-pins-honoured"; "-board"; "de10_lite" ];
  run_gate [ "-max-logic-elements"; "200"; "-max-fraction"; "0.9" ];
  run_gate [ "-max-logic-elements"; "100" ];
  run_gate [ "-max-fraction"; "0.001" ];
  (* The same compile against the wrong board's pin table. *)
  run_gate ~lines:3 [ "-pins-honoured"; "-board"; "de2_115" ];
  run_gate [ "-pins-honoured" ];
  [%expect
    {|
    exit 0  -meets-timing -fully-constrained -pins-honoured -board de10_lite
    exit 0  -max-logic-elements 200 -max-fraction 0.9
    exit 1  -max-logic-elements 100
      ("Design does not fit within budget" (("logic elements" 113 100)))
    exit 1  -max-fraction 0.001
      ("Design uses more of the part than allowed"
       (allowed "0.1% of each resource")
       (("logic elements" 113 49760) (pins 73 360)))
    exit 1  -pins-honoured -board de2_115
      ("Quartus did not honour every pin assignment"
       ((clock_50 (Placed_elsewhere (asked Y2) (placed P11)))
        (clock2_50 (Placed_elsewhere (asked AG14) (placed N14)))
      ... and 80 more lines
    exit 1  -pins-honoured
      ("-pins-honoured compares the placement against a board's pin table"
       (hint "pass -board, as [quartzite boards] names it"))
    |}]
;;

(* [pins -check] exits 1 on a table that differs from the .qsf. The DE2-115's own
   reference leaves most of the board undeclared, which is not a failure. *)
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

(* A .sta.rpt from a design the analyser never looked at, with a fit report beside it so
   the directory reads as a compile. The two timing gates are the ones it fails. *)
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
    (* Only the first line: the rest of each error names the files it read, which are in
       a temporary directory. *)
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
  (* A design that has grown past the tolerance since the file was written. *)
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
    quartzite-manifest.txt
    |}]
;;
