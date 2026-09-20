(* test_compile_settings.ml *)
open! Core
open Quartzite

let show inputs =
  List.iter (Build_inputs.assignments inputs) ~f:(fun (name, value) ->
    print_endline (Build_inputs.qsf_line ~name ~value))
;;

let%expect_test "every optimisation mode" =
  List.iter Compile_settings.Optimisation_mode.all ~f:(fun mode ->
    show (Compile_settings.optimisation_mode mode));
  [%expect
    {|
    set_global_assignment -name OPTIMIZATION_MODE BALANCED
    set_global_assignment -name OPTIMIZATION_MODE "HIGH PERFORMANCE EFFORT"
    set_global_assignment -name OPTIMIZATION_MODE "AGGRESSIVE PERFORMANCE"
    set_global_assignment -name OPTIMIZATION_MODE "AGGRESSIVE AREA"
    set_global_assignment -name OPTIMIZATION_MODE "HIGH POWER EFFORT"
    set_global_assignment -name OPTIMIZATION_MODE "AGGRESSIVE POWER"
    |}]
;;

let%expect_test "every fitter effort" =
  List.iter Compile_settings.Fitter_effort.all ~f:(fun effort ->
    show (Compile_settings.fitter_effort effort));
  [%expect
    {|
    set_global_assignment -name FITTER_EFFORT "AUTO FIT"
    set_global_assignment -name FITTER_EFFORT "STANDARD FIT"
    |}]
;;

let%expect_test "each switch, on and off" =
  List.iter
    [ "register_retiming", Compile_settings.register_retiming
    ; "physical_synthesis", Compile_settings.physical_synthesis
    ; "auto_global_clock", Compile_settings.auto_global_clock
    ]
    ~f:(fun (name, setting) ->
      printf "%s\n" name;
      List.iter [ true; false ] ~f:(fun enabled -> show (setting enabled)));
  [%expect
    {|
    register_retiming
    set_global_assignment -name PHYSICAL_SYNTHESIS_REGISTER_RETIMING ON
    set_global_assignment -name PHYSICAL_SYNTHESIS_REGISTER_RETIMING OFF
    physical_synthesis
    set_global_assignment -name PHYSICAL_SYNTHESIS_COMBO_LOGIC ON
    set_global_assignment -name PHYSICAL_SYNTHESIS_REGISTER_DUPLICATION ON
    set_global_assignment -name PHYSICAL_SYNTHESIS_COMBO_LOGIC OFF
    set_global_assignment -name PHYSICAL_SYNTHESIS_REGISTER_DUPLICATION OFF
    auto_global_clock
    set_global_assignment -name AUTO_GLOBAL_CLOCK ON
    set_global_assignment -name AUTO_GLOBAL_CLOCK OFF
    |}]
;;

let%expect_test "several settings and a seed, as one contribution" =
  show
    (Compile_settings.to_build_inputs
       ~optimisation_mode:Aggressive_performance
       ~fitter_effort:Standard
       ~register_retiming:true
       ~physical_synthesis:false
       ~auto_global_clock:true
       ~seed:2
       ());
  [%expect
    {|
    set_global_assignment -name OPTIMIZATION_MODE "AGGRESSIVE PERFORMANCE"
    set_global_assignment -name FITTER_EFFORT "STANDARD FIT"
    set_global_assignment -name PHYSICAL_SYNTHESIS_REGISTER_RETIMING ON
    set_global_assignment -name PHYSICAL_SYNTHESIS_COMBO_LOGIC OFF
    set_global_assignment -name PHYSICAL_SYNTHESIS_REGISTER_DUPLICATION OFF
    set_global_assignment -name AUTO_GLOBAL_CLOCK ON
    set_global_assignment -name SEED 2
    |}]
;;

let%expect_test "an omitted setting contributes nothing" =
  show (Compile_settings.to_build_inputs ~fitter_effort:Standard ());
  [%expect {| set_global_assignment -name FITTER_EFFORT "STANDARD FIT" |}]
;;

(* Two contributors setting one of these to different values is the collision
   [Build_inputs.combine] reports, and it reads the same here as it does for any other
   global assignment. *)
let%expect_test "two optimisation modes collide" =
  (match
     Build_inputs.combine
       (Compile_settings.optimisation_mode Aggressive_performance)
       (Compile_settings.optimisation_mode Aggressive_area)
   with
   | (_ : Build_inputs.t) -> print_endline "no exception"
   | exception exn -> print_s [%sexp (exn : exn)]);
  [%expect
    {|
    ("Two contributors set one global assignment to different values"
     (assignment OPTIMIZATION_MODE) (first "\"AGGRESSIVE PERFORMANCE\"")
     (second "\"AGGRESSIVE AREA\"")
     (hint
      "Quartus keeps the last value, so one of these never reaches the fitter; set it in one place"))
    |}]
;;
