(* test_pins.ml *)
open! Core
open Quartzite
module De10_lite_pins = Quartzite_de10_lite.Pins

let%expect_test "[scalar] and [bus]" =
  let show pins = List.iter pins ~f:(fun pin -> print_s [%sexp (pin : Pin.t)]) in
  show [ Pin.scalar ~port:"clock_50" ~io_standard:Lvttl_3v3 "PIN_P11" ];
  show (Pin.bus ~port:"key" ~io_standard:Schmitt_trigger_3v3 [ "PIN_B8"; "PIN_A7" ]);
  [%expect
    {|
    ((port clock_50) (index ()) (location PIN_P11) (io_standard Lvttl_3v3)
     (current_strength ()) (slew_rate ()))
    ((port key) (index (0)) (location PIN_B8) (io_standard Schmitt_trigger_3v3)
     (current_strength ()) (slew_rate ()))
    ((port key) (index (1)) (location PIN_A7) (io_standard Schmitt_trigger_3v3)
     (current_strength ()) (slew_rate ()))
    |}]
;;

let%expect_test "[bus] indexes LSB first, from [first_index]" =
  let names pins = List.map pins ~f:Pin.name in
  print_s
    [%sexp
      (names (Pin.bus ~port:"sw" ~io_standard:Lvttl_3v3 [ "PIN_C10"; "PIN_C11" ])
       : string list)];
  print_s
    [%sexp
      (names
         (Pin.bus
            ~port:"g_sensor_int"
            ~io_standard:Lvttl_3v3
            ~first_index:1
            [ "PIN_Y14"; "PIN_Y13" ])
       : string list)];
  [%expect
    {|
    (sw[0] sw[1])
    (g_sensor_int[1] g_sensor_int[2])
    |}]
;;

let%expect_test "[to_qsf_lines]" =
  let show pin = List.iter (Pin.to_qsf_lines pin) ~f:print_endline in
  show (Pin.scalar ~port:"clock_50" ~io_standard:Lvttl_3v3 "PIN_P11");
  show (List.nth_exn (Pin.bus ~port:"hex0" ~io_standard:Lvttl_3v3 [ "PIN_C14" ]) 0);
  (* The optional settings only show up when you ask for them. The DE10-Lite reference
     doesn't set either, but a board with a heavily loaded bus would. *)
  show
    (Pin.scalar
       ~port:"dram_clk"
       ~io_standard:Lvttl_3v3
       ~current_strength:Ma_16
       ~slew_rate:1
       "PIN_L14");
  [%expect
    {|
    set_location_assignment PIN_P11 -to clock_50
    set_instance_assignment -name IO_STANDARD "3.3-V LVTTL" -to clock_50
    set_location_assignment PIN_C14 -to hex0[0]
    set_instance_assignment -name IO_STANDARD "3.3-V LVTTL" -to hex0[0]
    set_location_assignment PIN_L14 -to dram_clk
    set_instance_assignment -name IO_STANDARD "3.3-V LVTTL" -to dram_clk
    set_instance_assignment -name CURRENT_STRENGTH_NEW "16MA" -to dram_clk
    set_instance_assignment -name SLEW_RATE 1 -to dram_clk
    |}]
;;

(* The table gets checked against Intel's own file, rather than against a comment saying
   somebody checked it once. *)

let vendored = "reference/de10_lite.qsf"

let installed =
  Reference_qsf.installed_reference
    ~relative_path:
      "Computer_Systems/DE10-Lite/DE10-Lite_Computer/verilog/DE10_Lite_Computer.qsf"
;;

let%expect_test "DE10-Lite pin table agrees with Intel's reference" =
  Reference_qsf.check ~what:"DE10-Lite" ~reference:vendored De10_lite_pins.all;
  [%expect {| |}]
;;

let%expect_test "the vendored copy still agrees with the installed original" =
  (* Does nothing if Quartus isn't installed, so this is fine on CI. *)
  Option.iter installed ~f:(fun reference ->
    Reference_qsf.check ~what:"DE10-Lite" ~reference De10_lite_pins.all);
  [%expect {| |}]
;;

let%expect_test "a seeded mismatch is reported" =
  (* Negative control. Without it, the empty expect blocks above would look exactly the
     same as a checker that compares nothing. *)
  let pins =
    match De10_lite_pins.all with
    | wrong_location :: _dropped :: rest ->
      { wrong_location with location = "PIN_ZZ99" }
      :: Pin.scalar ~port:"not_a_real_port" ~io_standard:Lvttl_3v3 "PIN_A1"
      :: rest
    | _ -> assert false
  in
  Reference_qsf.check ~what:"DE10-Lite" ~reference:vendored pins;
  [%expect
    {|
    ("Missing from the board" (what DE10-Lite) (pin clock2_50))
    ("Disagrees with the reference" (what DE10-Lite) (pin clock_50)
     (board ((location PIN_ZZ99) (io_standard Lvttl_3v3)))
     (reference ((location PIN_P11) (io_standard Lvttl_3v3))))
    ("Not in the reference" (what DE10-Lite) (pin not_a_real_port))
    |}]
;;

let%expect_test "every group is populated, and nothing is assigned twice" =
  List.iter De10_lite_pins.groups ~f:(fun (name, pins) ->
    printf "%-14s %3d\n" name (List.length pins));
  printf "%-14s %3d\n" "TOTAL" (List.length De10_lite_pins.all);
  let dup key = List.find_all_dups ~compare:String.compare key in
  print_s
    [%message
      ""
        ~duplicate_names:(dup (List.map De10_lite_pins.all ~f:Pin.name) : string list)
        ~duplicate_locations:
          (dup (List.map De10_lite_pins.all ~f:(fun pin -> pin.location)) : string list)];
  [%expect
    {|
    clocks           3
    switches        10
    keys             2
    leds            10
    seven_segment   48
    vga             14
    sdram           39
    gpio            36
    arduino         17
    accelerometer    6
    TOTAL          185
    ((duplicate_names ()) (duplicate_locations ()))
    |}]
;;

let%expect_test "which I/O standards the board actually uses" =
  List.map De10_lite_pins.all ~f:(fun pin -> Io_standard.to_qsf_string pin.io_standard)
  |> List.sort_and_group ~compare:String.compare
  |> List.iter ~f:(fun group ->
    printf "%3d  %s\n" (List.length group) (List.hd_exn group));
  [%expect
    {|
      2  3.3 V SCHMITT TRIGGER
    183  3.3-V LVTTL
    |}]
;;
