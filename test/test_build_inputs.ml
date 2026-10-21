open! Core
open Hardcaml
open Quartzite
module De10_lite = Quartzite_de10_lite.De10_lite
module Generator = Rtl_generator.Make (De10_lite)
module Constraints = Constraints.Make (De10_lite)

let show_raise f =
  match f () with
  | (_ : Build_inputs.t) -> print_endline "no exception"
  | exception exn -> print_s [%sexp (exn : exn)]
;;

let show inputs =
  List.iter (Build_inputs.assignments inputs) ~f:(fun (name, value) ->
    print_endline (Build_inputs.qsf_line ~name ~value));
  List.iter (Build_inputs.instance_assignments inputs) ~f:(fun assignment ->
    print_endline (Build_inputs.Instance_assignment.to_qsf_line assignment));
  List.iter (Build_inputs.sdc_constraints inputs) ~f:(fun constraint_ ->
    List.iter (Sdc.to_lines constraint_) ~f:print_endline);
  List.iter (Build_inputs.files_to_write inputs) ~f:(fun (name, contents) ->
    printf "file %s: %d bytes\n" name (String.length contents));
  Option.iter (Build_inputs.top_level_entity_override inputs) ~f:(printf "top: %s\n")
;;

let%expect_test "contributions combine in order" =
  show
    (Build_inputs.concat
       [ Build_inputs.qip_file "pll/pll.qip"
       ; Build_inputs.sdc [ Sdc.Derive_pll_clocks ]
       ; Build_inputs.mif_file "rom.mif"
       ; Build_inputs.generated_file ~name:"rom.mif" ~contents:"DEPTH = 256;\n"
       ; Build_inputs.global_assignment ~name:"IP_SEARCH_PATHS" ~value:"\"ip/\""
       ]);
  [%expect
    {|
    set_global_assignment -name QIP_FILE pll/pll.qip
    set_global_assignment -name MIF_FILE rom.mif
    set_global_assignment -name IP_SEARCH_PATHS "ip/"
    derive_pll_clocks
    file rom.mif: 13 bytes
    |}]
;;

let%expect_test "two instances of one IP give one line" =
  show
    (Build_inputs.concat
       [ Build_inputs.qip_file "uart.qip"
       ; Build_inputs.sdc [ Sdc.Derive_pll_clocks ]
       ; Build_inputs.qip_file "uart.qip"
       ; Build_inputs.sdc [ Sdc.Derive_pll_clocks ]
       ]);
  [%expect
    {|
    set_global_assignment -name QIP_FILE uart.qip
    derive_pll_clocks
    |}]
;;

let%expect_test "empty is the identity, and combining is associative" =
  let a = Build_inputs.qip_file "a.qip" in
  let b = Build_inputs.verilog_file "b.v" in
  let c = Build_inputs.sdc [ Sdc.Raw "set_max_delay 4.0" ] in
  let equal = Build_inputs.equal in
  printf
    "identity %b, associative %b\n"
    (equal (Build_inputs.combine Build_inputs.empty a) a
     && equal (Build_inputs.combine a Build_inputs.empty) a)
    (equal
       (Build_inputs.combine a (Build_inputs.combine b c))
       (Build_inputs.combine (Build_inputs.combine a b) c));
  [%expect {| identity true, associative true |}]
;;

let%expect_test "two things claiming the top level is an error naming both" =
  let wrapper = Build_inputs.top_level_entity "gpio_wrapper" in
  show (Build_inputs.combine wrapper wrapper);
  show_raise (fun () ->
    Build_inputs.combine wrapper (Build_inputs.top_level_entity "sdram_wrapper"));
  [%expect
    {|
    top: gpio_wrapper
    ("Two contributors each set the top-level entity" (left gpio_wrapper)
     (right sdram_wrapper)
     (hint "a project has one top level; drop one of them"))
    |}]
;;

let%expect_test "the same generated file twice, agreeing and disagreeing" =
  let rom contents = Build_inputs.generated_file ~name:"rom.mif" ~contents in
  show (Build_inputs.combine (rom "DEPTH = 256;\n") (rom "DEPTH = 256;\n"));
  show_raise (fun () ->
    Build_inputs.combine (rom "DEPTH = 256;\n") (rom "DEPTH = 512;\n"));
  [%expect
    {|
    file rom.mif: 13 bytes
    ("Two contributors generate different files under the same name"
     (file rom.mif) (hint "give one of them a different name"))
    |}]
;;

let%expect_test "one assignment set to two values, in one set of contributions" =
  let mode value =
    Build_inputs.global_assignment ~name:"INTERNAL_FLASH_UPDATE_MODE" ~value
  in
  show (Build_inputs.combine (mode "\"SINGLE IMAGE\"") (mode "\"SINGLE IMAGE\""));
  show_raise (fun () ->
    Build_inputs.combine (mode "\"SINGLE IMAGE\"") (mode "\"SINGLE COMP IMAGE\""));
  [%expect
    {|
    set_global_assignment -name INTERNAL_FLASH_UPDATE_MODE "SINGLE IMAGE"
    ("Two contributors set one global assignment to different values"
     (assignment INTERNAL_FLASH_UPDATE_MODE) (first "\"SINGLE IMAGE\"")
     (second "\"SINGLE COMP IMAGE\"")
     (hint
      "Quartus keeps the last value it reads, so one of these would not reach the fitter; set it in one place"))
    |}]
;;

let%expect_test "a file list takes as many values as it is given" =
  show
    (Build_inputs.concat
       [ Build_inputs.verilog_file "uart.v"
       ; Build_inputs.verilog_file "fifo.v"
       ; Build_inputs.mif_file "font.mif"
       ; Build_inputs.mif_file "gamma.mif"
       ]);
  [%expect
    {|
    set_global_assignment -name VERILOG_FILE uart.v
    set_global_assignment -name VERILOG_FILE fifo.v
    set_global_assignment -name MIF_FILE font.mif
    set_global_assignment -name MIF_FILE gamma.mif
    |}]
;;

let%expect_test "a design disagreeing with the board about an assignment" =
  let qsf build_inputs =
    match Constraints.qsf ~build_inputs ~project:"p" ~top:Generator.top_name () with
    | qsf ->
      List.iter (String.split_lines qsf) ~f:(fun line ->
        if String.is_substring line ~substring:"ENABLE_BOOT_SEL_PIN"
        then print_endline line)
    | exception exn -> print_s [%sexp (exn : exn)]
  in
  let boot_sel value =
    Build_inputs.global_assignment ~name:"ENABLE_BOOT_SEL_PIN" ~value
  in
  qsf (boot_sel "OFF");
  qsf (boot_sel "ON");
  [%expect
    {|
    set_global_assignment -name ENABLE_BOOT_SEL_PIN OFF
    ("Two contributors set one global assignment to different values"
     (assignment ENABLE_BOOT_SEL_PIN) (first ON) (second OFF)
     (hint
      "Quartus keeps the last value it reads, so one of these would not reach the fitter; set it in one place"))
    |}]
;;

let%expect_test "one instance assignment name over several targets" =
  let fast to_ =
    Build_inputs.instance_assignment ~name:"FAST_OUTPUT_REGISTER" ~value:"ON" ~to_
  in
  show
    (Build_inputs.concat
       [ fast "vga_r[*]"
       ; fast "vga_g[*]"
       ; fast "vga_r[*]"
       ; Build_inputs.virtual_pin "data[31..0]"
       ]);
  show_raise (fun () ->
    Build_inputs.combine
      (fast "vga_r[*]")
      (Build_inputs.instance_assignment
         ~name:"FAST_OUTPUT_REGISTER"
         ~value:"OFF"
         ~to_:"vga_r[*]"));
  [%expect
    {|
    set_instance_assignment -name FAST_OUTPUT_REGISTER ON -to vga_r[*]
    set_instance_assignment -name FAST_OUTPUT_REGISTER ON -to vga_g[*]
    set_instance_assignment -name VIRTUAL_PIN ON -to data[31..0]
    ("Two contributors set one instance assignment to different values"
     (assignment FAST_OUTPUT_REGISTER) (to_ vga_r[*]) (first ON) (second OFF)
     (hint
      "Quartus keeps the last value it reads, so one of these would not reach the fitter; set it in one place"))
    |}]
;;

let%expect_test "collect takes what was contributed inside it and nothing else" =
  Build_inputs.contribute (Build_inputs.qip_file "before.qip");
  let (), collected =
    Build_inputs.collect (fun () ->
      Build_inputs.contribute (Build_inputs.qip_file "inside.qip");
      let (), nested =
        Build_inputs.collect (fun () ->
          Build_inputs.contribute (Build_inputs.qip_file "nested.qip"))
      in
      show nested)
  in
  print_endline "--- outer";
  show collected;
  [%expect
    {|
    set_global_assignment -name QIP_FILE nested.qip
    --- outer
    set_global_assignment -name QIP_FILE inside.qip
    |}]
;;

let create_with_contributions _scope (i : Signal.t Generator.User_application.I.t) =
  Build_inputs.contribute
    (Build_inputs.concat
       [ Build_inputs.qip_file "pll/pll.qip"
       ; Build_inputs.sdc [ Sdc.Derive_pll_clocks ]
       ; Build_inputs.generated_file ~name:"notes.txt" ~contents:"generated\n"
       ]);
  { Generator.User_application.empty_output with leds = i.switches }
;;

let elaborate () =
  let buffer = Buffer.create 8192 in
  Generator.generate create_with_contributions (To_buffer buffer)
;;

let%expect_test "what a design contributes reaches the project files" =
  let build_inputs = elaborate () in
  let qsf = Constraints.qsf ~build_inputs ~project:"p" ~top:Generator.top_name () in
  let sdc = Constraints.sdc ~build_inputs () in
  List.iter (String.split_lines qsf) ~f:(fun line ->
    if
      String.is_substring line ~substring:"QIP_FILE"
      || String.is_substring line ~substring:"TOP_LEVEL_ENTITY"
    then print_endline line);
  List.iter (String.split_lines sdc) ~f:(fun line ->
    if String.is_substring line ~substring:"derive_" then print_endline line);
  [%expect
    {|
    set_global_assignment -name TOP_LEVEL_ENTITY de10_lite_top_pads
    set_global_assignment -name QIP_FILE pll/pll.qip
    derive_pll_clocks
    derive_clock_uncertainty
    |}]
;;

let%expect_test "a design's instance assignments sit between the globals and the pins" =
  let build_inputs =
    Generator.generate
      (fun _scope i ->
         Build_inputs.contribute
           (Build_inputs.concat
              [ Build_inputs.virtual_pin "sw[*]"
              ; Build_inputs.instance_assignment
                  ~name:"GLOBAL_SIGNAL"
                  ~value:"\"GLOBAL CLOCK\""
                  ~to_:"pixel_clock"
              ]);
         { Generator.User_application.empty_output with leds = i.switches })
      (To_buffer (Buffer.create 8192))
  in
  let lines =
    Constraints.qsf ~build_inputs ~project:"p" ~top:Generator.top_name ()
    |> String.split_lines
  in
  let index_of ~prefix =
    List.findi lines ~f:(fun _ line -> String.is_prefix line ~prefix)
    |> Option.value_exn
    |> fst
  in
  let first = index_of ~prefix:"set_instance_assignment -name VIRTUAL_PIN" in
  List.iteri lines ~f:(fun i line ->
    if i >= first - 2 && i <= index_of ~prefix:"set_location_assignment"
    then print_endline line);
  [%expect
    {|
    set_global_assignment -name ENABLE_BOOT_SEL_PIN OFF

    set_instance_assignment -name VIRTUAL_PIN ON -to sw[*]
    set_instance_assignment -name GLOBAL_SIGNAL "GLOBAL CLOCK" -to pixel_clock

    # core
    set_location_assignment PIN_C10 -to sw[0]
    |}]
;;

let%expect_test "elaborating the same design twice gives the same inputs" =
  let first = elaborate () in
  let second = elaborate () in
  printf "identical: %b\n" (Build_inputs.equal first second);
  show first;
  [%expect
    {|
    identical: true
    set_global_assignment -name QIP_FILE pll/pll.qip
    set_global_assignment -name VERILOG_FILE de10_lite_top_pads.v
    derive_pll_clocks
    file notes.txt: 10 bytes
    file de10_lite_top_pads.v: 1864 bytes
    top: de10_lite_top_pads
    |}]
;;

(* The DE10-Lite without its GPIO header, whose tristate wrapper would already be the top
   level. *)
module Bare_de10_lite = Quartzite.Board.Make (struct
    include De10_lite
    module Peripherals = Peripheral.None
  end)

let%expect_test "a design can name a different top-level entity" =
  let module Generator = Quartzite.Rtl_generator.Make (Bare_de10_lite) in
  let module Constraints = Quartzite.Constraints.Make (Bare_de10_lite) in
  let build_inputs =
    Generator.generate
      (fun _scope i ->
         Build_inputs.contribute
           (Build_inputs.concat
              [ Build_inputs.top_level_entity "de10_lite_wrapper"
              ; Build_inputs.verilog_file "de10_lite_wrapper.v"
              ]);
         { Generator.User_application.empty_output with leds = i.switches })
      (To_buffer (Buffer.create 8192))
  in
  let qsf = Constraints.qsf ~build_inputs ~project:"p" ~top:Generator.top_name () in
  List.iter (String.split_lines qsf) ~f:(fun line ->
    if
      String.is_substring line ~substring:"TOP_LEVEL_ENTITY"
      || String.is_substring line ~substring:"VERILOG_FILE"
    then print_endline line);
  [%expect
    {|
    set_global_assignment -name TOP_LEVEL_ENTITY de10_lite_wrapper
    set_global_assignment -name VERILOG_FILE de10_lite_top.v
    set_global_assignment -name VERILOG_FILE de10_lite_wrapper.v
    |}]
;;

let%expect_test "but not on a board whose tristate wrapper is already the top level" =
  match
    Generator.generate
      (fun _scope i ->
         Build_inputs.contribute (Build_inputs.top_level_entity "de10_lite_wrapper");
         { Generator.User_application.empty_output with leds = i.switches })
      (To_buffer (Buffer.create 8192))
  with
  | (_ : Build_inputs.t) -> print_endline "no error"
  | exception exn ->
    print_s (Exn.sexp_of_t exn);
    [%expect
      {|
      ("A design names its own top-level entity on a board with bidirectional pins"
       (board DE10-Lite) (entity de10_lite_wrapper)
       (hint
        "only the generated wrapper gives those pins an inout port, so it has to be the top level; drop the design's [Build_inputs.top_level_entity]"))
      |}]
;;
