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
  show
    (Input_delay
       { clock = "clk50"
       ; min_ns = 1.5
       ; max_ns = 5.4
       ; ports = [ "sw[*]" ]
       ; add_delay = false
       });
  show
    (Output_delay
       { clock = "sdram_clk"
       ; min_ns = -0.8
       ; max_ns = 1.5
       ; ports = [ "dram_dq[*]" ]
       ; add_delay = false
       });
  show
    (Sdc.multicycle
       ~from_:(Clocks [ "clk50" ])
       ~to_:(Clocks [ "vga_clk" ])
       ~setup:2
       ~hold:1
       ());
  show (Asynchronous_clock_groups [ [ "clk50" ]; [ "vga_clk"; "sdram_clk" ] ]);
  show (Raw "set_annotated_delay -net_delay");
  [%expect
    {|
    derive_pll_clocks
    derive_clock_uncertainty
    set_input_delay -clock clk50 -min 1.500 [get_ports {sw[*]}]
    set_input_delay -clock clk50 -max 5.400 [get_ports {sw[*]}]
    set_output_delay -clock sdram_clk -min -0.800 [get_ports {dram_dq[*]}]
    set_output_delay -clock sdram_clk -max 1.500 [get_ports {dram_dq[*]}]
    set_multicycle_path -from [get_clocks {clk50}] -to [get_clocks {vga_clk}] -setup -end 2
    set_multicycle_path -from [get_clocks {clk50}] -to [get_clocks {vga_clk}] -hold -end 1
    set_clock_groups -asynchronous -group {clk50} -group {vga_clk sdram_clk}
    set_annotated_delay -net_delay
    |}]
;;

let%expect_test "a clock forwarded out of a pin" =
  show
    (Create_generated_clock
       { name = "dram_clk_out"
       ; source = Raw "[get_pins {pll|altpll_component|auto_generated|pll1|clk[1]}]"
       ; target = Ports [ "dram_clk" ]
       ; multiply_by = None
       ; divide_by = None
       ; phase_degrees = None
       ; invert = false
       });
  show
    (Create_generated_clock
       { name = "spi_sclk"
       ; source = Clocks [ "clk50" ]
       ; target = Ports [ "gpio[0]" ]
       ; multiply_by = Some 1
       ; divide_by = Some 4
       ; phase_degrees = Some (-54.)
       ; invert = true
       });
  [%expect
    {|
    create_generated_clock -name dram_clk_out -source [get_pins {pll|altpll_component|auto_generated|pll1|clk[1]}] [get_ports {dram_clk}]
    create_generated_clock -name spi_sclk -source [get_clocks {clk50}] -multiply_by 1 -divide_by 4 -phase -54.000 -invert [get_ports {gpio[0]}]
    |}]
;;

let%expect_test "a virtual clock, and a bus with delays against two of them" =
  show (Create_virtual_clock { name = "cam_pclk_virtual"; period_ns = 40. });
  show
    (Input_delay
       { clock = "cam_pclk_virtual"
       ; min_ns = 1.
       ; max_ns = 3.
       ; ports = [ "cam_d[*]" ]
       ; add_delay = false
       });
  show
    (Input_delay
       { clock = "clk50"
       ; min_ns = 2.
       ; max_ns = 6.
       ; ports = [ "cam_d[*]" ]
       ; add_delay = true
       });
  [%expect
    {|
    create_clock -name cam_pclk_virtual -period 40.000
    set_input_delay -clock cam_pclk_virtual -min 1.000 [get_ports {cam_d[*]}]
    set_input_delay -clock cam_pclk_virtual -max 3.000 [get_ports {cam_d[*]}]
    set_input_delay -clock clk50 -add_delay -min 2.000 [get_ports {cam_d[*]}]
    set_input_delay -clock clk50 -add_delay -max 6.000 [get_ports {cam_d[*]}]
    |}]
;;

let%expect_test "an exception over any pair of collections" =
  show (Sdc.false_path ~from_:(Clocks [ "clk50" ]) ~to_:(Clocks [ "vga_clk" ]) ());
  show (Sdc.false_path ~from_:(Keepers [ "*" ]) ~to_:(Cells [ "reset_sync|*" ]) ());
  show (Sdc.false_path ~through:(Cells [ "cdc_sync|*" ]) ());
  show
    (Sdc.multicycle
       ~from_:(Clocks [ "clk50" ])
       ~through:(Cells [ "divider|*" ])
       ~to_:Registers
       ~setup:4
       ~hold:3
       ());
  show
    (Sdc.max_delay ~from_:(Keepers [ "*" ]) ~to_:(Ports [ "gpio[0]" ]) ~delay_ns:6.5 ());
  show
    (Sdc.min_delay ~from_:(Keepers [ "*" ]) ~to_:(Ports [ "gpio[0]" ]) ~delay_ns:0.5 ());
  show (Exclusive_clock_groups [ [ "clk50" ]; [ "clk50_2" ] ]);
  [%expect
    {|
    set_false_path -from [get_clocks {clk50}] -to [get_clocks {vga_clk}]
    set_false_path -from [get_keepers {*}] -to [get_cells {reset_sync|*}]
    set_false_path -through [get_cells {cdc_sync|*}]
    set_multicycle_path -from [get_clocks {clk50}] -through [get_cells {divider|*}] -to [all_registers] -setup -end 4
    set_multicycle_path -from [get_clocks {clk50}] -through [get_cells {divider|*}] -to [all_registers] -hold -end 3
    set_max_delay -from [get_keepers {*}] -to [get_ports {gpio[0]}] 6.500
    set_min_delay -from [get_keepers {*}] -to [get_ports {gpio[0]}] 0.500
    set_clock_groups -exclusive -group {clk50} -group {clk50_2}
    |}]
;;

let%expect_test "board clocks become one group each unless the board relates them" =
  let clk50_2 = clock "clk50_2" "clock2_50" 50_000_000 in
  let adc_clk = clock "adc_clk" "clock_adc_10" 10_000_000 in
  let clocks = [ clk50; clk50_2; adc_clk ] in
  let grouped related = show (Sdc.asynchronous_clock_groups ~clocks ~related) in
  grouped [];
  grouped [ [ clk50; adc_clk ] ];
  grouped [ [ adc_clk; clk50 ] ];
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
  show (Sdc.false_path_from_pins []);
  show
    (Input_delay
       { clock = "clk50"; min_ns = 0.; max_ns = 1.; ports = []; add_delay = false });
  show (Asynchronous_clock_groups []);
  show (Exclusive_clock_groups []);
  show (Sdc.false_path ());
  show (Sdc.max_delay ~from_:(Clocks []) ~delay_ns:1. ());
  [%expect {| |}]
;;

let%expect_test "sorting puts the file in an order Quartus can read" =
  let scrambled =
    [ Sdc.Raw "# last"
    ; Sdc.false_path_to_pins []
    ; Output_delay
        { clock = "clk50"
        ; min_ns = 0.
        ; max_ns = 1.
        ; ports = [ "ledr[*]" ]
        ; add_delay = false
        }
    ; Derive_clock_uncertainty
    ; Sdc.max_delay ~from_:(Keepers [ "*" ]) ~to_:(Ports [ "gpio[0]" ]) ~delay_ns:6.5 ()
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
    2 (Output_delay(clock clk50)(min_ns 0)(max_ns 1)(ports(ledr[*]))(add_delay false))
    3 (False_path(from_((Raw *)))(to_((Ports())))(through()))
    3 (Max_delay(from_((Keepers(*))))(to_((Ports(gpio[0]))))(through())(delay_ns 6.5))
    4 (Raw"# last")
    |}]
;;

let%expect_test "a generated clock lands after the clock it comes from" =
  let generated =
    Sdc.Create_generated_clock
      { name = "dram_clk_out"
      ; source = Clocks [ "clk50" ]
      ; target = Ports [ "dram_clk" ]
      ; multiply_by = None
      ; divide_by = None
      ; phase_degrees = None
      ; invert = false
      }
  in
  List.iter
    (Sdc.sort
       [ Derive_clock_uncertainty; generated; Derive_pll_clocks; Create_clock clk50 ])
    ~f:(fun t -> List.iter (Sdc.to_lines t) ~f:print_endline);
  [%expect
    {|
    create_clock -name clk50 -period 20.000 [get_ports clock_50]
    derive_pll_clocks
    create_generated_clock -name dram_clk_out -source [get_clocks {clk50}] [get_ports {dram_clk}]
    derive_clock_uncertainty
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

let%expect_test "[without_ports] takes out what a design's top level does not have" =
  let ports_gone = List.mem [ "sw[*]"; "clock2_50"; "gpio[*]" ] ~equal:String.equal in
  let clocks_gone = String.equal "clk50_2" in
  let show_without t =
    match Sdc.without_ports t ~ports_gone ~clocks_gone with
    | None -> print_endline "(dropped)"
    | Some t -> show t
  in
  show_without (Create_clock (clock "clk50_2" "clock2_50" 50_000_000));
  show_without (Create_clock clk50);
  show_without (Sdc.false_path_from_pins []);
  show_without (Sdc.false_path ~from_:(Ports [ "sw[*]"; "key[*]" ]) ~to_:Registers ());
  show_without (Sdc.false_path ~from_:(Ports [ "sw[*]"; "gpio[*]" ]) ~to_:Registers ());
  show_without (Asynchronous_clock_groups [ [ "clk50" ]; [ "clk50_2" ]; [ "adc_clk" ] ]);
  show_without (Asynchronous_clock_groups [ [ "clk50" ]; [ "clk50_2" ] ]);
  show_without
    (Input_delay
       { clock = "clk50_2"
       ; min_ns = 1.
       ; max_ns = 2.
       ; ports = [ "key[*]" ]
       ; add_delay = false
       });
  show_without (Raw "set_false_path -from [get_ports {sw[*]}]");
  [%expect
    {|
    (dropped)
    create_clock -name clk50 -period 20.000 [get_ports clock_50]
    set_false_path -from [get_ports {key[*]}] -to [all_registers]
    (dropped)
    set_clock_groups -asynchronous -group {clk50} -group {adc_clk}
    (dropped)
    (dropped)
    set_false_path -from [get_ports {sw[*]}]
    |}]
;;

let%expect_test "a generated clock on a port left off takes its constraints with it" =
  let module Constraints = Constraints.Make (Quartzite_de10_lite.De10_lite) in
  (* A clock forwarded out of [vga_hs], and an output delay on [vga_vs] against it. *)
  let forwarded =
    Build_inputs.sdc
      [ Create_generated_clock
          { name = "forwarded"
          ; source = Clocks [ "clk50" ]
          ; target = Ports [ "vga_hs" ]
          ; multiply_by = None
          ; divide_by = None
          ; phase_degrees = None
          ; invert = false
          }
      ; Output_delay
          { clock = "forwarded"
          ; min_ns = 0.
          ; max_ns = 1.
          ; ports = [ "vga_vs" ]
          ; add_delay = false
          }
      ]
  in
  let show build_inputs =
    Constraints.sdc ~build_inputs ()
    |> String.split_lines
    |> List.filter ~f:(String.is_substring ~substring:"forwarded")
    |> List.iter ~f:print_endline
  in
  print_endline "vga_hs on the top level:";
  show forwarded;
  print_endline "vga_hs left off:";
  show (Build_inputs.combine forwarded (Build_inputs.leave_pins_off [ "vga_hs" ]));
  [%expect
    {|
    vga_hs on the top level:
    create_generated_clock -name forwarded -source [get_clocks {clk50}] [get_ports {vga_hs}]
    set_output_delay -clock forwarded -min 0.000 [get_ports {vga_vs}]
    set_output_delay -clock forwarded -max 1.000 [get_ports {vga_vs}]
    vga_hs left off:
    |}]
;;
