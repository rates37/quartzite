open! Core
open Hardcaml
open Quartzite
module Board = Design.Make (Quartzite_de10_lite.De10_lite)
open Board

(* [count] reaches the LEDs. [hidden] reaches nothing but its probe. *)
let design scope (i : Signal.t I.t) =
  let open Signal in
  let rate =
    Probe.source scope ~clock:i.clock ~name:"rate" ~default:(Bits.of_int ~width:8 3)
  in
  let count =
    reg_fb (Reg_spec.create ~clock:i.clock ~clear:i.clear ()) ~width:num_leds ~f:(fun c ->
      c +: uresize rate num_leds)
  in
  let hidden =
    Utilities.free_running_counter ~clock:i.clock ~clear:i.clear ~enable:vdd ~width:16
  in
  let (_ : Signal.t) = Probe.probe scope ~clock:i.clock ~name:"hidden" hidden in
  { empty_output with leds = Probe.probe scope ~clock:i.clock ~name:"count" count }
;;

let verilog design =
  let buffer = Buffer.create 8192 in
  let (_ : Build_inputs.t) = Rtl_generator.generate design (To_buffer buffer) in
  Buffer.contents buffer
;;

let%expect_test "every probe and source is an instance, including an unused probe" =
  verilog design
  |> String.split_lines
  |> List.map ~f:String.strip
  |> List.filter ~f:(fun line ->
    List.exists
      [ "altsource_probe:"
      ; ".instance_id"
      ; ".probe_width"
      ; ".source_width"
      ; "source_initial"
      ]
      ~f:(fun substring -> String.is_substring line ~substring)
    || String.is_prefix line ~prefix:"altsource_probe")
  |> List.iter ~f:print_endline;
  [%expect
    {|
    altsource_probe
    #( .instance_id("9VH3"),
    .probe_width(0),
    .source_width(8),
    .source_initial_value("03"),
    altsource_probe
    #( .instance_id("IA0G"),
    .probe_width(10),
    .source_width(1),
    .source_initial_value("0"),
    altsource_probe
    #( .instance_id("78XJ"),
    .probe_width(16),
    .source_width(1),
    .source_initial_value("0"),
    |}]
;;

let%expect_test "outside [Rtl_generator] an unused probe is not emitted" =
  (* The negative control for the test above. A plain Hardcaml circuit has nothing to keep
     the instance so it is dropped. *)
  let scope = Scope.create ~flatten_design:false () in
  let a = Signal.input "a" 4 in
  let (_ : Signal.t) = Probe.probe scope ~clock:(Signal.input "clock" 1) ~name:"lost" a in
  let circuit = Circuit.create_exn ~name:"top" [ Signal.output "b" a ] in
  let buffer = Buffer.create 1024 in
  Rtl.output ~output_mode:(To_buffer buffer) Verilog circuit;
  printf
    "%d instances\n"
    (List.count
       (String.split_lines (Buffer.contents buffer))
       ~f:(fun line -> String.equal (String.strip line) "altsource_probe"));
  [%expect {| 0 instances |}]
;;

let%expect_test
    "each probe and source writes a manifest entry and the JTAG pin constraints"
  =
  let _circuit, _scope, build_inputs = Rtl_generator.circuit design in
  List.iter (Build_inputs.files_to_write build_inputs) ~f:(fun (name, contents) ->
    printf "%s: %s" name contents);
  print_endline
    (String.concat
       ~sep:"\n"
       (List.concat_map (Build_inputs.sdc_constraints build_inputs) ~f:Sdc.to_lines));
  [%expect
    {|
    probes/rate.sexp: ((name rate) (instance_id 9VH3) (width 8) (kind (Source (default 03))))
    probes/hidden.sexp: ((name hidden) (instance_id 78XJ) (width 16) (kind Probe))
    probes/count.sexp: ((name count) (instance_id IA0G) (width 10) (kind Probe))
    set_false_path -from [get_ports {altera_reserved_tdi altera_reserved_tms}]
    set_false_path -to [get_ports {altera_reserved_tdo}]
    |}]
;;

let%expect_test "the manifest reads back from an emitted project" =
  let dir = "probe_project" in
  let (_ : Build_inputs.t) =
    Project.emit design ~dir ~project:"probes" ~quartus_version:"18.1"
  in
  print_s [%sexp (Probe.read_manifest ~dir : Probe.Entry.t list Or_error.t)];
  print_s
    [%sexp (Probe.read_manifest ~dir:"no_such_directory" : Probe.Entry.t list Or_error.t)];
  [%expect
    {|
    (Ok
     (((name count) (instance_id IA0G) (width 10) (kind Probe))
      ((name hidden) (instance_id 78XJ) (width 16) (kind Probe))
      ((name rate) (instance_id 9VH3) (width 8) (kind (Source (default 03))))))
    (Ok ())
    |}]
;;

let%expect_test "in simulation a source is its default and a probe is its signal" =
  let sim = Sim.create design in
  Sim.release_reset sim;
  let before = Sim.leds sim in
  Sim.cycles sim 1;
  let after = Sim.leds sim in
  let to_int leds =
    Array.foldi leds ~init:0 ~f:(fun index acc on ->
      if on then acc lor (1 lsl index) else acc)
  in
  printf "count steps by %d\n" (to_int after - to_int before);
  [%expect {| count steps by 3 |}]
;;

let%expect_test "bad names and widths, and one name used twice, raise" =
  let attempt f =
    match f () with
    | (_ : _) -> print_endline "no error raised"
    | exception exn -> print_s [%sexp (exn : exn)]
  in
  let scope = Scope.create ~flatten_design:true () in
  let clock = Signal.gnd in
  attempt (fun () -> Probe.probe scope ~clock ~name:"has space" Signal.vdd);
  attempt (fun () -> Probe.probe scope ~clock ~name:"" Signal.vdd);
  attempt (fun () -> Probe.probe scope ~clock ~name:"wide" (Signal.zero 512));
  attempt (fun () ->
    Rtl_generator.circuit (fun scope (i : Signal.t I.t) ->
      let a = Probe.probe scope ~clock:i.clock ~name:"twice" i.switches in
      let (_ : Signal.t) = Probe.probe scope ~clock:i.clock ~name:"twice" i.buttons in
      { empty_output with leds = a }));
  [%expect
    {|
    ("A probe or source name must be non-empty and use only letters, digits, _ and -"
     (name "has space")
     (hint "the name is also the file name of its manifest entry"))
    ("A probe or source name must be non-empty and use only letters, digits, _ and -"
     (name "") (hint "the name is also the file name of its manifest entry"))
    ("A probe or source must be between 1 and 511 bits wide" (name wide)
     (width 512) (hint "split a wider value across several"))
    ("Two contributors generate different files under the same name"
     (file probes/twice.sexp) (hint "give one of them a different name"))
    |}]
;;

let%expect_test "host-side parsing" =
  let path =
    "/devices/10CL120(Y|Z)|EP3C120|..@1#USB-0/(link)/JTAG/(110:9 v0 #1)/issp_1_IA0G"
  in
  print_s [%sexp (Probe.instance_id_of_service_path path : string option)];
  print_s [%sexp (Probe.instance_id_of_service_path "/devices/x/master" : string option)];
  print_s
    [%sexp
      (Probe.bits_of_hex ~width:12 "0x7f5" |> Or_error.map ~f:Bits.to_int
       : int Or_error.t)];
  print_s [%sexp (Probe.bits_of_hex ~width:8 "0xzz" : Bits.t Or_error.t)];
  print_s
    [%sexp (System_console.parse_list "{/a b/issp_0_9VH3} /c/issp_1_IA0G" : string list)];
  [%expect
    {|
    (IA0G)
    ()
    (Ok 2037)
    (Error ("Not a hex value" (text 0xzz)))
    ("/a b/issp_0_9VH3" /c/issp_1_IA0G)
    |}]
;;
