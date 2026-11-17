open! Core
open Quartzite
module De10_lite = Quartzite_de10_lite.De10_lite
module Board = Design.Make (De10_lite)
open Board

let%expect_test "the check notices a port added on only one side" =
  let module Renamed = struct
    include De10_lite

    module Leds = Board_intf.Port (struct
        let name = "led"
        let width = num_leds
      end)
  end
  in
  Board_tests.check_ports_match_pins (module Renamed);
  [%expect
    {|
    ("RTL port has no pin assignment" (board DE10-Lite) (port led) (width 10))
    ("Pin assigned to a port the RTL does not have" (board DE10-Lite) (port ledr)
     (pins 10))
    |}]
;;

let%expect_test "the top-level name is shared, not written twice" =
  let qsf = Constraints.qsf ~project:"p" ~top:Rtl_generator.top_name () in
  printf "top_name = %s\n" Rtl_generator.top_name;
  String.split_lines qsf
  |> List.filter ~f:(fun line ->
    String.is_substring line ~substring:"TOP_LEVEL_ENTITY"
    || String.is_substring line ~substring:"VERILOG_FILE")
  |> List.iter ~f:print_endline;
  [%expect
    {|
    top_name = de10_lite_top
    set_global_assignment -name TOP_LEVEL_ENTITY de10_lite_top
    set_global_assignment -name VERILOG_FILE de10_lite_top.v
    |}]
;;

let%expect_test "the generated top level's ports" =
  let buffer = Buffer.create 8192 in
  let (_ : Build_inputs.t) =
    Rtl_generator.generate
      (fun _scope i -> { empty_output with leds = i.switches })
      (To_buffer buffer)
  in
  Buffer.contents buffer
  |> String.split_lines
  |> List.filter ~f:(fun line ->
    let line = String.strip line in
    String.is_prefix line ~prefix:"module "
    || String.is_prefix line ~prefix:"input "
    || String.is_prefix line ~prefix:"output ")
  |> List.iter ~f:(fun line -> print_endline (String.strip line));
  [%expect
    {|
    module de10_lite_top (
    input [9:0] sw;
    input [15:0] arduino_io_i;
    input arduino_reset_n;
    input clock2_50;
    input clock_50;
    input clock_adc_10;
    input [15:0] dram_dq_i;
    input [1:0] g_sensor_int;
    input g_sensor_sdo;
    input [35:0] gpio_i;
    input [1:0] key;
    output [9:0] ledr;
    output [7:0] hex0;
    output [7:0] hex1;
    output [7:0] hex2;
    output [7:0] hex3;
    output [7:0] hex4;
    output [7:0] hex5;
    output [35:0] gpio_o;
    output [35:0] gpio_oe;
    output [3:0] vga_r;
    output [3:0] vga_g;
    output [3:0] vga_b;
    output vga_hs;
    output vga_vs;
    output [12:0] dram_addr;
    output [1:0] dram_ba;
    output dram_cas_n;
    output dram_cke;
    output dram_clk;
    output dram_cs_n;
    output [15:0] dram_dq_o;
    output [15:0] dram_dq_oe;
    output [1:0] dram_dqm;
    output dram_ras_n;
    output dram_we_n;
    output g_sensor_cs_n;
    output g_sensor_sclk;
    output g_sensor_sdi;
    output [15:0] arduino_io_o;
    output [15:0] arduino_io_oe;
    |}]
;;

let%expect_test "[-emit-project] produces the project files and a manifest" =
  let dir = "emit_project_output" in
  let (_ : Build_inputs.t) =
    Project.emit
      (fun _scope i -> { empty_output with leds = i.switches })
      ~dir
      ~project:"de10_lite"
      ~quartus_version:"18.1"
  in
  Stdlib.Sys.readdir dir
  |> Array.to_list
  |> List.sort ~compare:String.compare
  |> List.iter ~f:print_endline;
  [%expect
    {|
    de10_lite.qpf
    de10_lite.qsf
    de10_lite.sdc
    de10_lite_top.v
    de10_lite_top_pads.v
    quartzite-manifest.txt
    |}]
;;

let show_raise f =
  match f () with
  | () -> print_endline "no exception"
  | exception exn -> print_s [%sexp (exn : exn)]
;;

let%expect_test "a design's extra argument is parsed before [create] runs" =
  let width = ref 1 in
  let read_by_create = ref None in
  let file = Filename_unix.temp_file "extra_args" ".v" in
  main
    ~argv:[| "main.exe"; "-width"; "3"; "-o"; file |]
    ~extra_args:[ "-width", Stdlib.Arg.Set_int width, "N  LEDs to drive" ]
    (fun _scope _ ->
       read_by_create := Some !width;
       empty_output);
  print_s [%message (!read_by_create : int option)];
  [%expect {| (!read_by_create (3)) |}]
;;

let%expect_test "an extra argument with one of main's keys raises, naming it" =
  show_raise (fun () ->
    main
      ~argv:[| "main.exe" |]
      ~extra_args:[ "-project", Stdlib.Arg.Unit ignore, "  clashes" ]
      (fun _scope _ -> empty_output));
  show_raise (fun () ->
    ignore
      (Project.usage ~extra_args:[ "-help", Stdlib.Arg.Unit ignore, "  clashes" ] ()
       : string));
  [%expect
    {|
    ("A design's extra argument has the same key as one of main's own"
     (key -project) (hint "rename the design's argument"))
    ("A design's extra argument has the same key as one of main's own"
     (key -help) (hint "rename the design's argument"))
    |}]
;;

let%expect_test "-help lists the design's arguments after main's" =
  Project.usage
    ~extra_args:[ "-period", Stdlib.Arg.Int ignore, "MS  Blink period" ]
    ~project:(lazy "unused")
    ()
  |> String.split_lines
  |> List.filter ~f:(fun line ->
    List.exists [ "-quartus-root"; "-project"; "-period"; "-help" ] ~f:(fun key ->
      String.is_prefix (String.strip line) ~prefix:key))
  |> List.iter ~f:print_endline;
  [%expect
    {|
    -project NAME  Project name (default set by the design)
    -quartus-root DIR  Use the Quartus install at DIR instead of looking for one
    -period MS  Blink period
    -help  Display this list of options
    |}]
;;

let%expect_test "an anonymous argument still raises" =
  show_raise (fun () ->
    main ~argv:[| "main.exe"; "stray" |] (fun _scope _ -> empty_output));
  [%expect {| ("Unexpected argument" stray) |}]
;;

let%expect_test "the design's default project name is forced after parsing" =
  let period_ms = ref 500 in
  let dir = Filename_unix.temp_dir "project_default" "" in
  main
    ~quartus_version:"18.1"
    ~argv:[| "main.exe"; "-period"; "250"; "-emit-project"; dir |]
    ~extra_args:[ "-period", Stdlib.Arg.Set_int period_ms, "MS  Blink period" ]
    ~project:(lazy (sprintf "blinker_%dms" !period_ms))
    (fun _scope _ -> empty_output);
  (* The listing names the temporary directory, which differs on each run. *)
  let (_ : string) = [%expect.output] in
  print_s [%message (Sys_unix.file_exists_exn (dir ^/ "blinker_250ms.qsf") : bool)];
  [%expect {| ("Sys_unix.file_exists_exn (dir ^/ \"blinker_250ms.qsf\")" true) |}]
;;
