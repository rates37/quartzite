(* test_de10_lite.ml *)

(* What is specific to the DE10-Lite.

   The conformance suite that every board has to pass is in [Board_tests], which runs it
   for this board. Anything that prints board-specific output belongs here instead,
   because a suite shared between boards can only agree on printing nothing. *)

open! Core
open Quartzite
module De10_lite = Quartzite_de10_lite.De10_lite
module Board = Design.Make (De10_lite)

(* The board's .mli already ascribes [Board_intf.S], so this is a second opinion. *)
module _ : Board_intf.S = De10_lite

(* Compile-time checks that nothing has been sealed. If either of these stops compiling,
   the board's .mli has started hiding things, and you won't be able to write a design
   against its peripherals or pass a PLL to anything in [Max10]. *)
let _pll_identity (t : De10_lite.Device.Pll.t) : Quartzite_max10.Pll.t = t

let _peripheral_identity (i : Hardcaml.Signal.t De10_lite.Peripherals.I.t)
  : Hardcaml.Signal.t Quartzite_de10_lite.Peripherals.I.t
  =
  i
;;

let%expect_test "identity and counts" =
  print_s
    [%message
      ""
        ~name:(De10_lite.name : string)
        ~device:(De10_lite.device : string)
        ~family:(Family.to_string De10_lite.Device.family : string)
        ~block_ram:(Block_ram.to_string De10_lite.Device.block_ram : string)
        ~jtag_idcode:(sprintf "0x%08X" De10_lite.Device.jtag_idcode : string)];
  print_s
    [%message
      ""
        ~switches:(De10_lite.num_switches : int)
        ~keys:(De10_lite.num_keys : int)
        ~leds:(De10_lite.num_leds : int)
        ~seven_segment:(De10_lite.num_seven_segment : int)
        ~keys_active_low:(De10_lite.keys_active_low : bool)
        ~seven_segment_active_low:(De10_lite.seven_segment_active_low : bool)];
  [%expect
    {|
    ((name DE10-Lite) (device 10M50DAF484C7G) (family "MAX 10") (block_ram M9K)
     (jtag_idcode 0x031050DD))
    ((switches 10) (keys 2) (leds 10) (seven_segment 6) (keys_active_low true)
     (seven_segment_active_low true))
    |}]
;;

let%expect_test "clocks" =
  List.iter De10_lite.clocks ~f:(fun clock ->
    printf
      !"%-8s %-14s %d Hz  %.1f ns%s\n"
      clock.name
      clock.port
      clock.frequency_hz
      (Clock.period_ns clock)
      (if Clock.equal clock De10_lite.primary_clock then "  (primary)" else ""));
  [%expect
    {|
    clk50    clock_50       50000000 Hz  20.0 ns  (primary)
    clk50_2  clock2_50      50000000 Hz  20.0 ns
    adc_clk  clock_adc_10   10000000 Hz  100.0 ns
    |}]
;;

(* A design names the other oscillators instead of indexing [clocks]. This one reads the
   ADC clock by name, which is what the on-die ADC needs, and it would stop compiling
   rather than change meaning if the board reordered its clock list. *)
let _adc_clock_by_name (i : Hardcaml.Signal.t Board.I.t) = i.other_clocks.adc

let%expect_test "the clocks a design can name" =
  List.iter
    De10_lite.Clocks.(
      to_list (map2 port_names clocks ~f:(fun field clock -> field, clock)))
    ~f:(fun (field, (clock : Clock.t)) ->
      printf "i.other_clocks.%-6s %-14s %d Hz\n" field clock.port clock.frequency_hz);
  (* The extra ports the design interface gains, over and above the primary [clock]. *)
  List.iter
    Board.I.(to_list port_names)
    ~f:(fun name ->
      if String.is_prefix name ~prefix:"clock_" then printf "port %s\n" name);
  [%expect
    {|
    i.other_clocks.clk2   clock2_50      50000000 Hz
    i.other_clocks.adc    clock_adc_10   10000000 Hz
    port clock_clk2
    port clock_adc
    |}]
;;

let%expect_test "the board's pin groups" =
  List.iter De10_lite.Pins.groups ~f:(fun (name, pins) ->
    printf "%-12s %3d\n" name (List.length pins));
  printf
    "%-12s %3d of %d transcribed\n"
    "TOTAL"
    (List.length De10_lite.Pins.all)
    (List.length Quartzite_de10_lite.Pins.all);
  [%expect
    {|
    core          73
    TOTAL         73 of 185 transcribed
    |}]
;;

let%expect_test "MAX 10 has both an ADC and user flash" =
  let describe_adc (module Adc : Adc_intf.S) =
    [%message
      ""
        ~primitive:(Adc.primitive : string)
        ~resolution_bits:(Adc.resolution_bits : int)
        ~blocks:(Adc.num_blocks : int)
        ~channels_per_block:(Adc.num_channels : int)
        ~cumulative_samples_per_second:(Adc.max_sample_rate_hz : int)]
  in
  let describe_ufm (module Ufm : Ufm_intf.S) =
    [%message
      ""
        ~primitive:(Ufm.primitive : string)
        ~total_bits:(Ufm.total_bits : int)
        ~sector_bits:(Ufm.sector_bits : int list)]
  in
  print_s [%sexp (Option.map De10_lite.Device.on_die_adc ~f:describe_adc : Sexp.t option)];
  print_s [%sexp (Option.map De10_lite.Device.user_flash ~f:describe_ufm : Sexp.t option)];
  [%expect
    {|
    (((primitive altera_modular_adc) (resolution_bits 12) (blocks 2)
      (channels_per_block 16) (cumulative_samples_per_second 1000000)))
    (((primitive altera_onchip_flash) (total_bits 524288)
      (sector_bits (262144 262144))))
    |}]
;;

let%expect_test "unimplemented device features fail loudly rather than silently" =
  (* Why the device says [Some (module Adc)] rather than [None]: a design reaching for the
     ADC before it exists gets an error, not a wrong answer about the hardware. *)
  let (module Adc : Adc_intf.S) = Option.value_exn De10_lite.Device.on_die_adc in
  (match
     Adc.create
       (Hardcaml.Scope.create ~flatten_design:true ())
       (Adc.I.map Adc.I.port_widths ~f:Hardcaml.Signal.zero)
   with
   | _ -> print_endline "unexpectedly produced an ADC"
   | exception exn -> print_s [%sexp (exn : exn)]);
  [%expect {| ("[Max10.Adc.create] is not implemented yet" (part 10M50)) |}]
;;

(* The PLL a VGA design needs, solved against the board's own oscillator. 25.175 MHz is
   not a ratio of 50 MHz, so return is the nearest one the counters hold. *)
let%expect_test "a pixel clock off the board's oscillator" =
  let config =
    Quartzite_max10.Pll.Config.create
      ~input:De10_lite.primary_clock
      ~outputs:[ Quartzite_max10.Pll.Output.create ~frequency_hz:25_175_000 () ]
      ()
    |> Or_error.ok_exn
  in
  print_s
    [%message
      ""
        ~factors:(Quartzite_max10.Pll.Config.factors config : (int * int) list)
        ~actual_hz:(Quartzite_max10.Pll.Config.actual_frequencies_hz config : float list)
        ~error_ppm:(Quartzite_max10.Pll.Config.error_ppm config : float list)];
  [%expect
    {|
    ((factors ((145 288))) (actual_hz (25173611.111111112))
     (error_ppm (-55.169369965762108)))
    |}]
;;

let%expect_test "MAX 10 configuration assignments Cyclone IV has no equivalent of" =
  List.iter De10_lite.extra_global_assignments ~f:print_endline;
  print_s [%sexp (De10_lite.reference_qsf : string option)];
  [%expect
    {|
    set_global_assignment -name ENABLE_CONFIGURATION_PINS OFF
    set_global_assignment -name ENABLE_BOOT_SEL_PIN OFF
    (Computer_Systems/DE10-Lite/DE10-Lite_Computer/verilog/DE10_Lite_Computer.qsf)
    |}]
;;

(* MAX 10 configures from flash on the same die, and a design with a ROM needs a
   configuration mode that puts the memory contents into that image. The mode comes from
   the device, and only when something in the design initialises a memory, so a design
   without one carries no line at all. *)
let%expect_test "the configuration mode a ROM asks for reaches the .qsf once" =
  let qsf design =
    let build_inputs =
      Board.Rtl_generator.generate design (To_buffer (Buffer.create 8192))
    in
    Board.Constraints.qsf ~build_inputs ~project:"p" ~top:Board.Rtl_generator.top_name ()
    |> String.split_lines
    |> List.filter ~f:(String.is_substring ~substring:"INTERNAL_FLASH_UPDATE_MODE")
  in
  let leds _scope (i : _ Board.User_application.I.t) =
    { Board.User_application.empty_output with leds = i.switches }
  in
  let rom scope (i : _ Board.User_application.I.t) =
    let contents = Array.init 4 ~f:(fun value -> Hardcaml.Bits.of_int ~width:10 value) in
    let address = Hardcaml.Signal.select i.switches 1 0 in
    { Board.User_application.empty_output with
      leds = Board.Memory.rom scope ~contents ~clock:i.clock ~address
    }
  in
  print_s
    [%message
      "" ~without_a_rom:(qsf leds : string list) ~with_a_rom:(qsf rom : string list)];
  [%expect
    {|
    ((without_a_rom ())
     (with_a_rom
      ("set_global_assignment -name INTERNAL_FLASH_UPDATE_MODE \"SINGLE IMAGE WITH ERAM\"")))
    |}]
;;

let%expect_test "the board, drawn" =
  let sim =
    Board.Sim.create (fun _scope (i : _ Board.User_application.I.t) ->
      { Board.User_application.empty_output with leds = i.switches })
  in
  Board.Sim.release_reset sim;
  Board.Sim.set_switches sim 0b0110100110;
  Board.Sim.press sim 0;
  Board.Sim.cycles sim 1;
  print_string (Board.Sim.to_ascii sim);
  [%expect
    {|
    SW    ▼▲▲▼▲▼▼▲▲▼      LEDR  ○●●○●○○●●○
    KEY   [ ] [*]         HEX   [ ][ ][ ][ ][ ][ ]
    |}]
;;
