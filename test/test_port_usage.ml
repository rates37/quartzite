open! Core
open Hardcaml
open Quartzite
module De10_lite = Quartzite_de10_lite.De10_lite
module Board = Design.Make (De10_lite)
open Board

let bits flags =
  String.of_list
    (List.rev_map (Array.to_list flags) ~f:(fun flag -> if flag then '1' else '0'))
;;

let show_reads ?(hierarchical = false) ?(database = true) create =
  let create = if hierarchical then User_application.hierarchical create else create in
  let circuit, scope, _ = Rtl_generator.circuit create in
  let database = Option.some_if database (Scope.circuit_database scope) in
  List.iter (Port_usage.read_bits ?database circuit) ~f:(fun (port, read) ->
    printf "%-8s %s\n" port (bits read))
;;

(* Reads switches 3 and 2 through one select, switch 0 alone, and key 1 into a
   register. *)
let some_switches _scope (i : Signal.t I.t) =
  let open Signal in
  let held = reg (Reg_spec.create ~clock:i.clock ()) i.buttons.:(1) in
  { empty_output with
    leds = uresize (concat_msb [ held; i.switches.:[3, 2]; i.switches.:(0) ]) num_leds
  }
;;

let%expect_test "only the bits an output depends on are read" =
  show_reads some_switches;
  [%expect
    {|
    sw       0000001101
    clock_50 1
    key      10
    |}]
;;

let%expect_test "into a design wrapped in [hierarchical], with and without the database" =
  show_reads ~hierarchical:true some_switches;
  print_endline "without the database:";
  show_reads ~hierarchical:true ~database:false some_switches;
  [%expect
    {|
    arduino_reset_n 0
    arduino_io_i 0000000000000000
    g_sensor_int 00
    g_sensor_sdo 0
    dram_dq_i 0000000000000000
    gpio_i   000000000000000000000000000000000000
    key      10
    sw       0000001101
    clock_adc_10 0
    clock2_50 0
    clock_50 1
    without the database:
    arduino_reset_n 1
    arduino_io_i 1111111111111111
    g_sensor_int 11
    g_sensor_sdo 1
    dram_dq_i 1111111111111111
    gpio_i   111111111111111111111111111111111111
    key      11
    sw       1111111111
    clock_adc_10 1
    clock2_50 1
    clock_50 1
    |}]
;;

let%expect_test "[constant_bits] through a concatenation" =
  let open Signal in
  let mixed = concat_msb [ vdd; input "x" 1; gnd ] in
  print_s [%sexp (Port_usage.constant_bits mixed : bool option array)];
  [%expect {| ((false) () (true)) |}]
;;

(* The pins a design keeps, through the whole flow: the wrapper's ports, the .qsf and
   the .sdc. *)
let show_pins create =
  let circuit, scope, build_inputs = Rtl_generator.circuit create in
  let wrapper = Rtl_generator.wrapper circuit scope in
  let kept = List.map (Tristate_wrapper.pins wrapper) ~f:fst in
  let assigned =
    Constraints.qsf ~build_inputs ~project:"p" ~top:Rtl_generator.top_name ()
    |> String.split_lines
    |> List.filter_map ~f:(fun line ->
      match String.split line ~on:' ' with
      | [ "set_location_assignment"; _; "-to"; target ] -> Some target
      | _ -> None)
  in
  let differ = List.filter kept ~f:(Fn.non (List.mem assigned ~equal:String.equal)) in
  let extra = List.filter assigned ~f:(Fn.non (List.mem kept ~equal:String.equal)) in
  if not (List.is_empty differ && List.is_empty extra)
  then
    print_s
      [%message "Wrapper and .qsf disagree" (differ : string list) (extra : string list)];
  let inputs, outputs =
    List.partition_tf (Tristate_wrapper.pins wrapper) ~f:(fun (_, direction) ->
      Tristate_wrapper.equal_direction direction Input)
  in
  printf "inputs:  %s\n" (String.concat ~sep:" " (List.map inputs ~f:fst));
  printf "others:  %d\n" (List.length outputs);
  printf "left off: %d\n" (List.length (Build_inputs.pins_left_off build_inputs));
  Constraints.sdc ~build_inputs ()
  |> String.split_lines
  |> List.filter ~f:(fun line ->
    String.is_prefix line ~prefix:"create_clock"
    || String.is_prefix line ~prefix:"set_false_path -from [get_ports")
  |> List.iter ~f:print_endline
;;

let%expect_test "a design that reads one switch keeps that switch's pin" =
  show_pins (fun _scope (i : Signal.t I.t) ->
    { empty_output with leds = Signal.(uresize i.switches.:(0) num_leds) });
  [%expect
    {|
    inputs:  sw[0]
    others:  98
    left off: 86
    set_false_path -from [get_ports {sw[*]}] -to [all_registers]
    |}]
;;

let%expect_test "a header pin that is read stays as an input" =
  show_pins (fun _scope (i : Signal.t I.t) ->
    let header = i.peripherals.gpio in
    let module Gpio = Quartzite_de10_lite.Peripherals.Gpio in
    { empty_output with
      leds = Signal.uresize (Gpio.read header (Gpio.Pin.of_index 4)) num_leds
    });
  [%expect
    {|
    inputs:  gpio[4]
    others:  98
    left off: 86
    set_false_path -from [get_ports {gpio[*]}] -to [all_registers]
    |}]
;;

(* Two outputs of the hierarchical instance, each through its own select, so the search
   reaches the instance by two paths. *)
let two_paths _scope (i : Signal.t I.t) =
  let open Signal in
  { empty_output with
    leds = uresize (concat_msb [ i.switches.:(5); i.switches.:(0) ]) num_leds
  ; seven_segment =
      List.init num_seven_segment ~f:(fun _ ->
        Seven_segment.of_hex_nibble i.switches.:[9, 6])
  }
;;

let%expect_test "an instance reached by two paths is walked once" =
  let circuit, scope, _ =
    Rtl_generator.circuit (User_application.hierarchical two_paths)
  in
  let walks = Hashtbl.create (module String) in
  let reads =
    Port_usage.read_bits
      ~database:(Scope.circuit_database scope)
      ~on_walk:(fun walked -> Hashtbl.incr walks (Circuit.name walked))
      circuit
  in
  List.iter
    (Hashtbl.to_alist walks |> List.sort ~compare:[%compare: string * int])
    ~f:(fun (name, n) -> printf "%s walked %d times\n" name n);
  printf "sw %s\n" (bits (List.Assoc.find_exn reads "sw" ~equal:String.equal));
  [%expect
    {|
    de10_lite_top walked 1 times
    user_application walked 1 times
    sw 1111100001
    |}]
;;
