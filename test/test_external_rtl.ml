open! Core
open Hardcaml
open Quartzite
module De10_lite = Quartzite_de10_lite.De10_lite
module Board = Design.Make (De10_lite)
open Board

let inverter_v =
  {|module inverter (input wire [9:0] data, output wire [9:0] result);
  assign result = ~data;
endmodule
|}
;;

module Ports = struct
  module I = struct
    type 'a t = { data : 'a [@bits 10] } [@@deriving hardcaml]
  end

  module O = struct
    type 'a t = { result : 'a [@bits 10] } [@@deriving hardcaml]
  end
end

(* Only the [emit] test below reads this path, and it writes its own copy of the source
   first. dune runs each partition of the inline tests as a separate process in this one
   directory, so when the module loads, a file written here could be rewritten by every
   process while another one reads it. This race introduced some inconsistency in running
   tests, so this is the workaround. *)
let inverter_path = "inverter.v"

module type External_rtl_instance = sig
  val create
    :  ?instance:string
    -> ?parameters:Hardcaml.Parameter.t list
    -> ?simulation_model:(Signal.t Ports.I.t -> Signal.t Ports.O.t)
    -> Scope.t
    -> Signal.t Ports.I.t
    -> Signal.t Ports.O.t
end

module Inverter = External_rtl.Make (struct
    let entity = "inverter"
    let sources = [ External_rtl.Source.file inverter_path ]

    module I = Ports.I
    module O = Ports.O
  end)

let model (i : Signal.t Ports.I.t) = { Ports.O.result = Signal.( ~: ) i.data }

let design_with
      (module M : External_rtl_instance)
      ?simulation_model
      ()
      scope
      (i : Signal.t I.t)
  =
  let { Ports.O.result } =
    M.create ?simulation_model ~instance:"inverter" scope { Ports.I.data = i.switches }
  in
  { empty_output with leds = result }
;;

let design ?simulation_model () = design_with (module Inverter) ?simulation_model ()

let show inputs =
  List.iter (Build_inputs.assignments inputs) ~f:(fun (name, value) ->
    print_endline (Build_inputs.qsf_line ~name ~value));
  List.iter (Build_inputs.files_to_write inputs) ~f:(fun (name, contents) ->
    printf "write %s: %d bytes\n" name (String.length contents));
  List.iter (Build_inputs.files_to_copy inputs) ~f:(fun (name, source) ->
    printf "copy %s from %s\n" name source)
;;

let print_exn exn =
  let rec redact : Sexp.t -> Sexp.t = function
    | Atom atom ->
      Atom (String.substr_replace_all atom ~pattern:(Stdlib.Sys.getcwd ()) ~with_:"<cwd>")
    | List sexps -> List (List.map sexps ~f:redact)
  in
  print_s (redact [%sexp (exn : exn)])
;;

let%expect_test "each kind of source, and what it adds to the project" =
  show
    (Build_inputs.concat
       (List.map
          ~f:External_rtl.Source.to_build_inputs
          [ External_rtl.Source.file "rtl/uart_rx.v"
          ; External_rtl.Source.file "vendor/ddr.vhd" ~name:"ip/ddr.vhd"
          ; External_rtl.Source.generated ~name:"ip/wrapper.sv" ~contents:"// wrapper\n"
          ; External_rtl.Source.copy_only "vendor/ddr_phy.v" ~name:"ip/ddr_phy.v"
          ; External_rtl.Source.directory "vendor/include"
          ]));
  [%expect
    {|
    set_global_assignment -name VERILOG_FILE uart_rx.v
    set_global_assignment -name VHDL_FILE ip/ddr.vhd
    set_global_assignment -name SYSTEMVERILOG_FILE ip/wrapper.sv
    set_global_assignment -name SEARCH_PATH vendor/include
    write ip/wrapper.sv: 11 bytes
    copy uart_rx.v from rtl/uart_rx.v
    copy ip/ddr.vhd from vendor/ddr.vhd
    copy ip/ddr_phy.v from vendor/ddr_phy.v
    |}]
;;

(* A Windows Quartus driven from WSL cannot read /mnt/c/..., and Error (12006) follows for
   every entity it should have found there. *)
let%expect_test "an absolute SEARCH_PATH is written relative to the project" =
  let show_search_paths directories =
    List.map directories ~f:Build_inputs.search_path
    |> Build_inputs.concat
    |> Build_inputs.relative_search_paths
         ~project_directory:"/mnt/c/work/blinky/_build/default/quartus/build"
    |> Build_inputs.assignments
    |> List.iter ~f:(fun (name, value) ->
      print_endline (Build_inputs.qsf_line ~name ~value))
  in
  show_search_paths
    [ "/mnt/c/ip/gen/synthesis"
    ; "/mnt/c/work/blinky/vendor/./include/"
    ; "/mnt/c/work/blinky/_build/default/quartus/build"
    ; "vendor/include"
    ];
  [%expect
    {|
    set_global_assignment -name SEARCH_PATH ../../../../../../ip/gen/synthesis
    set_global_assignment -name SEARCH_PATH ../../../../vendor/include
    set_global_assignment -name SEARCH_PATH .
    set_global_assignment -name SEARCH_PATH vendor/include
    |}];
  (try show_search_paths [ "/mnt/d/ip" ] with
   | exn -> print_s [%sexp (exn : exn)]);
  [%expect
    {|
    ("A SEARCH_PATH directory is on a different drive from the project"
     (directory /mnt/d/ip)
     (project_directory /mnt/c/work/blinky/_build/default/quartus/build)
     (hint
      "the path is written relative to the project, and no relative path crosses drives; copy the files in with [Source.copy_only] or move the project"))
    |}]
;;

let%expect_test "a source whose extension names no assignment" =
  (match External_rtl.Source.file "vendor/core.edf" with
   | (_ : External_rtl.Source.t) -> print_endline "no exception"
   | exception exn -> print_exn exn);
  [%expect
    {|
    ("No .qsf assignment is known for this file extension" (file core.edf)
     (known (.v .sv .vhd .vhdl .qip .qsys .mif .hex .sdc))
     (hint
      "name the assignment yourself with [global_assignment], or rename the file"))
    |}]
;;

let%expect_test "a design instantiating the module contributes it" =
  let _circuit, _scope, build_inputs =
    Rtl_generator.circuit (design ~simulation_model:model ())
  in
  show build_inputs;
  [%expect
    {|
    set_global_assignment -name VERILOG_FILE inverter.v
    set_global_assignment -name VERILOG_FILE de10_lite_top_pads.v
    write de10_lite_top_pads.v: 2051 bytes
    copy inverter.v from inverter.v
    |}]
;;

let%expect_test "the instance appears in the generated Verilog" =
  let buffer = Buffer.create 8192 in
  let (_ : Build_inputs.t) =
    Rtl_generator.generate (design ~simulation_model:model ()) (To_buffer buffer)
  in
  Buffer.contents buffer
  |> String.split_lines
  |> List.filter ~f:(fun line -> String.is_substring line ~substring:"inverter")
  |> List.iter ~f:(fun line -> print_endline (String.strip line));
  [%expect
    {|
    inverter
    inverter
    |}]
;;

let%expect_test "[emit] copies the source into the project directory" =
  (* A fresh directory per run, so no other test process can touch the source or the
     project while this test reads them. The copy keeps the filename inverter.v. *)
  let scratch = Stdlib.Filename.temp_dir "test_external_rtl" "" in
  let source = scratch ^/ "inverter_source.v" in
  Out_channel.write_all source ~data:inverter_v;
  let module From_scratch = External_rtl.Make (struct
      let entity = "inverter"
      let sources = [ External_rtl.Source.file ~name:"inverter.v" source ]

      module I = Ports.I
      module O = Ports.O
    end)
  in
  let dir = scratch ^/ "project" in
  let build_inputs =
    Project.emit
      (design_with (module From_scratch) ~simulation_model:model ())
      ~dir
      ~project:"de10_lite"
      ~quartus_version:"18.1"
  in
  Stdlib.Sys.readdir dir
  |> Array.to_list
  |> List.sort ~compare:String.compare
  |> List.iter ~f:print_endline;
  printf
    "\nthe copy has the contents of the file on disk: %b\n"
    (String.equal (In_channel.read_all (dir ^/ "inverter.v")) inverter_v);
  printf "\nreported by [emitted_files]:\n";
  List.iter (Project.emitted_files ~project:"de10_lite" build_inputs) ~f:(printf "  %s\n");
  [%expect
    {|
    de10_lite.qpf
    de10_lite.qsf
    de10_lite.sdc
    de10_lite_top.v
    de10_lite_top_pads.v
    inverter.v
    quartzite-manifest.txt

    the copy has the contents of the file on disk: true

    reported by [emitted_files]:
      de10_lite_top.v
      de10_lite.qsf
      de10_lite.sdc
      de10_lite.qpf
      de10_lite_top_pads.v
      inverter.v
      quartzite-manifest.txt
    |}]
;;

let%expect_test "[emit] with a source that is not there" =
  let module Missing = External_rtl.Make (struct
      let entity = "inverter"
      let sources = [ External_rtl.Source.file "rtl/not_here.v" ]

      module I = Ports.I
      module O = Ports.O
    end)
  in
  let design scope (i : Signal.t I.t) =
    let { Ports.O.result } =
      Missing.create ~simulation_model:model scope { Ports.I.data = i.switches }
    in
    { empty_output with leds = result }
  in
  (match
     Project.emit
       design
       ~dir:"external_rtl_missing"
       ~project:"de10_lite"
       ~quartus_version:"18.1"
   with
   | (_ : Build_inputs.t) -> print_endline "no exception"
   | exception exn -> print_exn exn);
  [%expect
    {|
    ("Cannot read a file the design contributes to the project"
     (file rtl/not_here.v) (working_directory <cwd>)
     (error "rtl/not_here.v: No such file or directory")
     (hint
      "the path is resolved when this program runs, so give an absolute one or run from the directory it is relative to"))
    |}]
;;

let%expect_test "a simulation runs the model" =
  let sim = Sim.create (design ~simulation_model:model ()) in
  Sim.release_reset sim;
  Sim.set_switches sim 0b0000011111;
  Sim.cycles sim 1;
  print_string (Sim.to_string sim);
  [%expect
    {|
    SW    ▼▼▼▼▼▲▲▲▲▲      LEDR  ●●●●●○○○○○
    KEY   [ ] [ ]         HEX   [ ][ ][ ][ ][ ][ ]
    |}]
;;

let%expect_test "a simulation with no model raises, naming the entity" =
  (match Sim.create (design ()) with
   | (_ : Sim.t) -> print_endline "no exception"
   | exception exn -> print_exn exn);
  [%expect
    {|
    ("This external RTL module has no simulation model" (entity inverter)
     (hint
      "Cyclesim cannot read the source file, so pass [~simulation_model] to describe the module in Hardcaml, or build the design in a scope that does not flatten"))
    |}]
;;
