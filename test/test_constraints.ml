(* test_constraints.ml *)

(* [Constraints] itself. The board-generic checks - every pin has an I/O standard, the
   clocks are constrained - live in [Board_tests], which runs them for every board. What is
   here is the negative controls for those checks, plus the bits that are about the
   generated text rather than about a board. *)

open! Core
open Quartzite
module De10_lite = Quartzite_de10_lite.De10_lite
module Constraints = Constraints.Make (De10_lite)

let lines_matching text ~substring =
  String.split_lines text
  |> List.count ~f:(fun line -> String.is_substring line ~substring)
;;

let%expect_test "a pin cannot reach the .qsf without its I/O standard" =
  (* Negative control for the check in [Board_tests]. [Pin.to_qsf_lines] is what keeps the
     counts equal, so the guard is only worth anything if it would notice them differing. *)
  let qsf = Constraints.qsf ~project:"p" ~top:"t" () in
  let sabotaged =
    String.split_lines qsf
    |> List.filter ~f:(fun line ->
      not (String.is_substring line ~substring:{|IO_STANDARD "3.3 V SCHMITT TRIGGER"|}))
    |> String.concat_lines
  in
  printf
    "locations=%d standards=%d\n"
    (lines_matching sabotaged ~substring:"set_location_assignment")
    (lines_matching sabotaged ~substring:"-name IO_STANDARD");
  [%expect {| locations=73 standards=71 |}]
;;

let%expect_test "an oscillator left out of the clock groups is noticed" =
  (* Negative control for [Board_tests.check_clock_groups]. No board [Board.Make] accepts
     can produce either of these files so the check is aimed at the text instead. *)
  let aim sdc =
    Board_tests.check_clock_groups ~what:"Sabotaged" ~clocks:De10_lite.clocks ~sdc
  in
  aim (Constraints.sdc ());
  aim "set_clock_groups -asynchronous -group {clk50} -group {clk50_2}";
  aim "set_clock_groups -asynchronous -group {clk50 adc_clk} -group {clk50_2 adc_clk}";
  aim "derive_clock_uncertainty";
  [%expect
    {|
    ("A clock is in no asynchronous clock group, so it is analysed against every other clock on the board"
     (board Sabotaged) (clocks (adc_clk)))
    ("A clock is in more than one asynchronous clock group" (board Sabotaged)
     (adc_clk))
    ("A clock is in no asynchronous clock group, so it is analysed against every other clock on the board"
     (board Sabotaged) (clocks (adc_clk clk50 clk50_2)))
    |}]
;;

let%expect_test "identity comes from the board, not from a literal" =
  let qsf = Constraints.qsf ~project:"my_project" ~top:"my_top" () in
  String.split_lines qsf
  |> List.filter ~f:(fun line ->
    List.exists [ "FAMILY"; "DEVICE"; "TOP_LEVEL_ENTITY"; "SDC_FILE" ] ~f:(fun name ->
      String.is_substring line ~substring:("-name " ^ name)))
  |> List.iter ~f:print_endline;
  [%expect
    {|
    set_global_assignment -name FAMILY "MAX 10"
    set_global_assignment -name DEVICE 10M50DAF484C7G
    set_global_assignment -name TOP_LEVEL_ENTITY my_top
    set_global_assignment -name SDC_FILE my_project.sdc
    |}]
;;

let%expect_test "a seed sweep replaces the processor count rather than adding one" =
  (* The generated .qsf sets NUM_PARALLEL_PROCESSORS so that no compile emits Warning
     (18236). A sweep runs several compiles at once and needs a smaller number, so
     [Toolchain.with_seed] has to strip the line it finds before appending its own. Two
     lines would leave Quartus reading the last one, which is the sweep's, but only by
     accident. *)
  let qsf = Constraints.qsf ~project:"p" ~top:"t" () in
  let show what text =
    printf
      "%-6s %d\n"
      what
      (lines_matching text ~substring:"-name NUM_PARALLEL_PROCESSORS")
  in
  show "base" qsf;
  show "sweep" (Toolchain.with_seed ~qsf ~seed:3 ~processors:2);
  [%expect
    {|
    base   1
    sweep  1
    |}]
;;

(* The board, this module and a design each write global assignments without seeing the
   others so the .qsf is the first place a disagreement between them is visible. *)
let%expect_test "one global assignment cannot carry two values" =
  let show build_inputs ~name =
    match Constraints.qsf ~build_inputs ~project:"p" ~top:"t" () with
    | qsf ->
      String.split_lines qsf
      |> List.filter ~f:(String.is_substring ~substring:("-name " ^ name))
      |> List.iter ~f:print_endline
    | exception exn -> print_s [%sexp (exn : exn)]
  in
  (* The DE10-Lite sets ENABLE_BOOT_SEL_PIN itself, so a design that sets it too is the
     board against a design. *)
  show
    (Build_inputs.global_assignment ~name:"ENABLE_BOOT_SEL_PIN" ~value:"ON")
    ~name:"ENABLE_BOOT_SEL_PIN";
  show
    (Build_inputs.global_assignment ~name:"ENABLE_BOOT_SEL_PIN" ~value:"OFF")
    ~name:"ENABLE_BOOT_SEL_PIN";
  (* DEVICE comes from [qsf] itself, out of [B.device]. *)
  show
    (Build_inputs.global_assignment ~name:"DEVICE" ~value:"10M08SAU169C8G")
    ~name:"DEVICE";
  (* A file list carries one entry per line, so the design's source joins the top level
     instead of replacing it. *)
  show (Build_inputs.verilog_file "counter.v") ~name:"VERILOG_FILE";
  [%expect
    {|
    ("Two contributors set one global assignment to different values"
     (assignment ENABLE_BOOT_SEL_PIN) (first ON) (second OFF)
     (hint
      "Quartus keeps the last value, so one of these never reaches the fitter; set it in one place"))
    set_global_assignment -name ENABLE_BOOT_SEL_PIN OFF
    ("Two contributors set one global assignment to different values"
     (assignment DEVICE) (first 10M50DAF484C7G) (second 10M08SAU169C8G)
     (hint
      "Quartus keeps the last value, so one of these never reaches the fitter; set it in one place"))
    set_global_assignment -name VERILOG_FILE t.v
    set_global_assignment -name VERILOG_FILE counter.v
    |}]
;;

let%expect_test "asynchronous ports are false-pathed, timed ones are not" =
  let sdc = Constraints.sdc () in
  List.iter [ "sw"; "key"; "ledr"; "hex5"; "vga_r"; "dram_dq" ] ~f:(fun port ->
    printf
      "%-8s %s\n"
      port
      (if String.is_substring sdc ~substring:(port ^ "[*]") then "false path" else "timed"));
  [%expect
    {|
    sw       false path
    key      false path
    ledr     false path
    hex5     false path
    vga_r    timed
    dram_dq  timed
    |}]
;;

let%expect_test "[write_all] produces the three files" =
  (* Relative, so this lands in the test's own build directory. *)
  let dir = "write_all_output" in
  (try Stdlib.Sys.mkdir dir 0o755 with
   | Sys_error _ -> ());
  Constraints.write_all ~dir ~project:"proj" ~top:"top" ~quartus_version:"18.1" ();
  Stdlib.Sys.readdir dir
  |> Array.to_list
  |> List.sort ~compare:String.compare
  |> List.iter ~f:print_endline;
  [%expect
    {|
    proj.qpf
    proj.qsf
    proj.sdc
    |}]
;;
