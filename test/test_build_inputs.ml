(* test_build_inputs.ml *)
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
  List.iter (Build_inputs.qsf_assignments inputs) ~f:print_endline;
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
  (* A driver states what it needs without knowing whether
     anything else in the design needs the same thing. *)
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
     (hint "only one thing can own the top level; drop one of them"))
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

(* A design that needs something in the project files says that while it elaborates. *)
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
    set_global_assignment -name TOP_LEVEL_ENTITY de10_lite_top
    set_global_assignment -name QIP_FILE pll/pll.qip
    derive_pll_clocks
    derive_clock_uncertainty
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
    derive_pll_clocks
    file notes.txt: 10 bytes
    |}]
;;

let%expect_test "a design can name a different top-level entity" =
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
