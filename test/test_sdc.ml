(* test_sdc.ml *)
open! Core
open Quartzite

let clock name port frequency_hz = { Clock.name; port; frequency_hz }
let clk50 = clock "clk50" "clock_50" 50_000_000
let pixel_clock = clock "vga_clk" "vga_clock" 25_175_000
let show t = List.iter (Sdc.to_lines t) ~f:print_endline

let%expect_test "a clock constraint takes its period from the frequency" =
  show (Create_clock clk50);
  show (Create_clock pixel_clock);
  [%expect
    {|
    create_clock -name clk50 -period 20.000 [get_ports clock_50]
    create_clock -name vga_clk -period 39.722 [get_ports vga_clock]
    |}]
;;

let%expect_test "the constraints a design writes by hand" =
  show Derive_pll_clocks;
  show Derive_clock_uncertainty;
  show (Input_delay { clock = "clk50"; min_ns = 1.5; max_ns = 5.4; ports = [ "sw[*]" ] });
  show
    (Output_delay
       { clock = "sdram_clk"; min_ns = -0.8; max_ns = 1.5; ports = [ "dram_dq[*]" ] });
  show
    (Multicycle
       { from_ = "[get_clocks clk50]"; to_ = "[get_clocks vga_clk]"; setup = 2; hold = 1 });
  show (Asynchronous_clock_groups [ [ "clk50" ]; [ "vga_clk"; "sdram_clk" ] ]);
  show (Raw "set_max_delay -from [get_ports gpio[0]] 4.0");
  [%expect
    {|
    derive_pll_clocks
    derive_clock_uncertainty
    set_input_delay -clock clk50 -min 1.500 [get_ports {sw[*]}]
    set_input_delay -clock clk50 -max 5.400 [get_ports {sw[*]}]
    set_output_delay -clock sdram_clk -min -0.800 [get_ports {dram_dq[*]}]
    set_output_delay -clock sdram_clk -max 1.500 [get_ports {dram_dq[*]}]
    set_multicycle_path -from [get_clocks clk50] -to [get_clocks vga_clk] -setup -end 2
    set_multicycle_path -from [get_clocks clk50] -to [get_clocks vga_clk] -hold -end 1
    set_clock_groups -asynchronous -group {clk50} -group {vga_clk sdram_clk}
    set_max_delay -from [get_ports gpio[0]] 4.0
    |}]
;;

let%expect_test "board clocks become one group each unless the board relates them" =
  let clk50_2 = clock "clk50_2" "clock2_50" 50_000_000 in
  let adc_clk = clock "adc_clk" "clock_adc_10" 10_000_000 in
  let clocks = [ clk50; clk50_2; adc_clk ] in
  let grouped related = show (Sdc.asynchronous_clock_groups ~clocks ~related) in
  grouped [];
  (* A group is emitted where its first member sits in [clocks], so writing the group
     the other way round gives the same line. *)
  grouped [ [ clk50; adc_clk ] ];
  grouped [ [ adc_clk; clk50 ] ];
  (* One group over everything relates every clock to every other, which is what saying
     nothing already does. *)
  grouped [ [ clk50; clk50_2; adc_clk ] ];
  show (Sdc.asynchronous_clock_groups ~clocks:[ clk50 ] ~related:[]);
  [%expect
    {|
    set_clock_groups -asynchronous -group {clk50} -group {clk50_2} -group {adc_clk}
    set_clock_groups -asynchronous -group {clk50 adc_clk} -group {clk50_2}
    set_clock_groups -asynchronous -group {clk50 adc_clk} -group {clk50_2}
    |}]
;;

let%expect_test "a bus becomes one pattern, not one per bit" =
  let leds =
    Pin.bus
      ~port:"ledr"
      ~io_standard:Io_standard.Lvttl_3v3
      [ "PIN_A8"; "PIN_A9"; "PIN_A10" ]
  in
  let clock_pin =
    { Pin.port = "clock_50"
    ; index = None
    ; location = "PIN_P11"
    ; io_standard = Io_standard.Lvttl_3v3
    ; current_strength = None
    ; slew_rate = None
    }
  in
  show (Sdc.false_path_to_pins leds);
  show (Sdc.false_path_from_pins (clock_pin :: leds));
  [%expect
    {|
    set_false_path -from * -to [get_ports {ledr[*]}]
    set_false_path -from [get_ports {clock_50 ledr[*]}] -to [all_registers]
    |}]
;;

let%expect_test "a constraint over no ports says nothing at all" =
  (* [get_ports {}] matches nothing and Quartus warns about it, so a board with no
     asynchronous outputs should produce no line rather than an empty pattern. *)
  show (Sdc.false_path_from_pins []);
  show (Input_delay { clock = "clk50"; min_ns = 0.; max_ns = 1.; ports = [] });
  show (Asynchronous_clock_groups []);
  [%expect {| |}]
;;

let%expect_test "sorting puts the file in an order Quartus can read" =
  let scrambled =
    [ Sdc.Raw "# last"
    ; Sdc.false_path_to_pins []
    ; Output_delay { clock = "clk50"; min_ns = 0.; max_ns = 1.; ports = [ "ledr[*]" ] }
    ; Derive_clock_uncertainty
    ; Asynchronous_clock_groups [ [ "clk50" ]; [ "vga_clk" ] ]
    ; Create_clock pixel_clock
    ; Derive_pll_clocks
    ; Create_clock clk50
    ]
  in
  List.iter (Sdc.sort scrambled) ~f:(fun t ->
    printf "%d %s\n" (Sdc.group t) (Sexp.to_string [%sexp (t : Sdc.t)]));
  [%expect
    {|
    0 (Create_clock((name vga_clk)(port vga_clock)(frequency_hz 25175000)))
    0 (Create_clock((name clk50)(port clock_50)(frequency_hz 50000000)))
    0 Derive_pll_clocks
    0 Derive_clock_uncertainty
    1 (Asynchronous_clock_groups((clk50)(vga_clk)))
    2 (Output_delay(clock clk50)(min_ns 0)(max_ns 1)(ports(ledr[*])))
    3 (False_path_to_ports())
    4 (Raw"# last")
    |}]
;;

let%expect_test "clocks stay in the order the board gave them" =
  List.iter
    (Sdc.sort
       [ Sdc.Create_clock clk50; Derive_clock_uncertainty; Create_clock pixel_clock ])
    ~f:(fun t -> List.iter (Sdc.to_lines t) ~f:print_endline);
  [%expect
    {|
    create_clock -name clk50 -period 20.000 [get_ports clock_50]
    create_clock -name vga_clk -period 39.722 [get_ports vga_clock]
    derive_clock_uncertainty
    |}]
;;
