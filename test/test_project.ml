(* test_project.ml *)
open! Core
open Hardcaml
open Quartzite
module De10_lite = Quartzite_de10_lite.De10_lite

(* Strips the bit index off a Quartus target: "sw[3]" is one bit of the port "sw". *)
let base_port target =
  match String.lsplit2 target ~on:'[' with
  | Some (port, _) -> port
  | None -> target
;;

let qsf_ports qsf =
  String.split_lines qsf
  |> List.filter_map ~f:(fun line ->
    match String.split (String.strip line) ~on:' ' with
    | [ "set_location_assignment"; _; "-to"; target ] -> Some (base_port target)
    | _ -> None)
  |> List.sort_and_group ~compare:String.compare
  |> List.map ~f:(fun group -> List.hd_exn group, List.length group)
  |> Map.of_alist_exn (module String)
;;

(* The important consistency check.

   The Verilog port list and the .qsf assignment targets both come out of the same board
   module, so in principle they can't disagree. In practice that stops being true as soon
   as someone adds a port on one side and forgets the other, and both failures are quiet:
   a port with no pin assignment floats, and a pin assigned to a port that doesn't exist
   is ignored by Quartus without complaint.

   Written over [Board_intf.S] so a later board gets it for free. *)
let check_board (module B : Board_intf.S) =
  let module Generator = Rtl_generator.Make (B) in
  let module Constraints = Constraints.Make (B) in
  let rtl =
    (Generator.Top.I.(to_list port_names_and_widths)
     @ Generator.Top.O.(to_list port_names_and_widths))
    |> Map.of_alist_exn (module String)
  in
  let qsf = qsf_ports (Constraints.qsf ~project:"p" ~top:Generator.top_name) in
  printf "%s: %d RTL ports, %d assigned ports\n" B.name (Map.length rtl) (Map.length qsf);
  Map.iter2 rtl qsf ~f:(fun ~key ~data ->
    match data with
    | `Left width ->
      print_s [%message "RTL port has no pin assignment" ~port:key ~(width : int)]
    | `Right pins ->
      print_s
        [%message "Pin assigned to a port the RTL does not have" ~port:key ~(pins : int)]
    | `Both (width, pins) ->
      if width <> pins
      then
        print_s
          [%message
            "Port width does not match its pin count"
              ~port:key
              ~rtl_width:(width : int)
              ~assigned_pins:(pins : int)])
;;

let%expect_test "the Verilog ports and the .qsf targets are the same set" =
  check_board (module De10_lite);
  [%expect {| DE10-Lite: 12 RTL ports, 12 assigned ports |}]
;;

let%expect_test "the check notices a port added on only one side" =
  (* Negative control. Without it, the empty block above would look the same as a check
     that compares nothing at all. Renaming the LED port leaves the ten pins on "ledr"
     while the RTL now calls the port "led", so both halves of the check should fire. *)
  let module Renamed = struct
    include De10_lite

    let leds_port = "led"
  end
  in
  check_board (module Renamed);
  [%expect
    {|
    DE10-Lite: 12 RTL ports, 12 assigned ports
    ("RTL port has no pin assignment" (port led) (width 10))
    ("Pin assigned to a port the RTL does not have" (port ledr) (pins 10))
    |}]
;;

let%expect_test "the top-level name is shared, not written twice" =
  let module Generator = Rtl_generator.Make (De10_lite) in
  let module Constraints = Constraints.Make (De10_lite) in
  let qsf = Constraints.qsf ~project:"p" ~top:Generator.top_name in
  printf "top_name = %s\n" Generator.top_name;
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
  let module Generator = Rtl_generator.Make (De10_lite) in
  let buffer = Buffer.create 8192 in
  Generator.generate
    (fun _scope i -> { Generator.User_application.empty_output with leds = i.switches })
    (To_buffer buffer);
  (* Just the port declarations. The body is the reset counter plus the wiring. *)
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
    input clock2_50;
    input clock_50;
    input clock_adc_10;
    input [1:0] key;
    output [9:0] ledr;
    output [7:0] hex0;
    output [7:0] hex1;
    output [7:0] hex2;
    output [7:0] hex3;
    output [7:0] hex4;
    output [7:0] hex5;
    |}]
;;

let%expect_test "polarity is applied at the boundary, not in the design" =
  (* End to end, by simulating the real top level.

     Grepping the generated Verilog for a "~" doesn't prove anything here, because the
     inversion lands on an intermediate wire; a textual check passes whether or not it's
     wired to the right place.

     [key] is active low, so pressing a button pulls its pin to 0 and the design should
     see a 1. The design under test copies [buttons] straight to the low LEDs. *)
  let module Generator = Rtl_generator.Make (De10_lite) in
  let module Sim = Cyclesim.With_interface (Generator.Top.I) (Generator.Top.O) in
  let sim =
    Sim.create
      (Generator.create
         (fun _scope i ->
            { Generator.User_application.empty_output with
              leds = Signal.concat_msb [ Signal.zero 8; i.buttons ]
            })
         (Scope.create ~flatten_design:true ()))
  in
  let inputs = Cyclesim.inputs sim in
  let outputs = Cyclesim.outputs sim in
  List.iter [ 0b11; 0b10; 0b01; 0b00 ] ~f:(fun pins ->
    inputs.keys := Bits.of_int ~width:2 pins;
    Cyclesim.cycle sim;
    printf
      "key pins %s -> design sees buttons %s\n"
      (Bits.to_bstr !(inputs.keys))
      (Bits.to_bstr (Bits.select !(outputs.leds) 1 0)));
  [%expect
    {|
    key pins 11 -> design sees buttons 00
    key pins 10 -> design sees buttons 01
    key pins 01 -> design sees buttons 10
    key pins 00 -> design sees buttons 11
    |}]
;;

let%expect_test "a digit driven from the design reads back as that character" =
  (* The whole path in one go: the design asks for a hex glyph, the generator packs it
     and inverts it for the common-anode display, and [Seven_segment.to_char] reads the
     physical port back. Drop either inversion and every row below comes out wrong. *)
  let module Generator = Rtl_generator.Make (De10_lite) in
  let module Sim = Cyclesim.With_interface (Generator.Top.I) (Generator.Top.O) in
  let sim =
    Sim.create
      (Generator.create
         (fun _scope i ->
            let glyph = Seven_segment.of_hex_nibble (Signal.select i.switches 3 0) in
            { Generator.User_application.empty_output with
              seven_segment =
                glyph :: List.tl_exn Generator.User_application.empty_output.seven_segment
            })
         (Scope.create ~flatten_design:true ()))
  in
  let inputs = Cyclesim.inputs sim in
  let outputs = Cyclesim.outputs sim in
  List.iter [ 0x0; 0x4; 0x8; 0xF ] ~f:(fun value ->
    inputs.switches := Bits.of_int ~width:De10_lite.num_switches value;
    Cyclesim.cycle sim;
    let port = !(List.hd_exn outputs.seven_segment) in
    printf
      "switches %X -> hex0 = 0b%s -> reads %s\n"
      value
      (Bits.to_bstr port)
      (match Seven_segment.to_char port with
       | Some c -> Printf.sprintf "%C" c
       | None -> "unreadable"));
  [%expect
    {|
    switches 0 -> hex0 = 0b11000000 -> reads '0'
    switches 4 -> hex0 = 0b10011001 -> reads '4'
    switches 8 -> hex0 = 0b10000000 -> reads '8'
    switches F -> hex0 = 0b10001110 -> reads 'F'
    |}]
;;

let%expect_test "[-emit-project] produces four files" =
  let module Project = Project.Make (De10_lite) in
  let module Generator = Rtl_generator.Make (De10_lite) in
  let dir = "emit_project_output" in
  Project.emit
    (fun _scope i -> { Generator.User_application.empty_output with leds = i.switches })
    ~dir
    ~project:"de10_lite"
    ~quartus_version:"18.1";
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
    |}]
;;

let%expect_test "the decimal point reaches the top bit of the physical port" =
  (* [Rtl_generator] packs dp as bit 7 and then inverts the lot. Worth checking through a
     simulation rather than by reading the packing code, since getting the bit position
     wrong would light the wrong lamp and nothing else would notice. *)
  let module Generator = Rtl_generator.Make (De10_lite) in
  let module Sim = Cyclesim.With_interface (Generator.Top.I) (Generator.Top.O) in
  let sim =
    Sim.create
      (Generator.create
         (fun _scope i ->
            let glyph = Seven_segment.of_hex_nibble (Signal.select i.switches 3 0) in
            (* SW9 drives the decimal point. *)
            { Generator.User_application.empty_output with
              seven_segment =
                Seven_segment.with_decimal_point glyph (Signal.select i.switches 9 9)
                :: List.tl_exn Generator.User_application.empty_output.seven_segment
            })
         (Scope.create ~flatten_design:true ()))
  in
  let inputs = Cyclesim.inputs sim in
  let outputs = Cyclesim.outputs sim in
  List.iter
    [ 0x4, false; 0x4, true ]
    ~f:(fun (value, point) ->
      inputs.switches
      := Bits.of_int ~width:De10_lite.num_switches (value lor if point then 1 lsl 9 else 0);
      Cyclesim.cycle sim;
      let port = !(List.hd_exn outputs.seven_segment) in
      printf
        "sw=%X point=%-5b -> hex0 = 0b%s -> reads %s, point %s\n"
        value
        point
        (Bits.to_bstr port)
        (match Seven_segment.to_char port with
         | Some c -> Printf.sprintf "%C" c
         | None -> "unreadable")
        (if Seven_segment.decimal_point_is_lit port then "on" else "off"));
  [%expect
    {|
    sw=4 point=false -> hex0 = 0b10011001 -> reads '4', point off
    sw=4 point=true  -> hex0 = 0b00011001 -> reads '4', point on
    |}]
;;
