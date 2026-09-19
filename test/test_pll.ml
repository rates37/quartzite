(* test_pll.ml *)
open! Core
open Hardcaml
open Hardcaml.Signal
open Quartzite
module De10_lite = Quartzite_de10_lite.De10_lite
module Board = Design.Make (De10_lite)
module Attribute = Quartzite_max10.Attribute
module Pll = Quartzite_max10.Pll

let clk50 = De10_lite.primary_clock

let config ?tolerance_ppm outputs =
  Pll.Config.create ?tolerance_ppm ~input:clk50 ~outputs () |> Or_error.ok_exn
;;

let single ?tolerance_ppm ?phase_degrees ?duty_cycle_percent frequency_hz =
  config
    ?tolerance_ppm
    [ Pll.Output.create ?phase_degrees ?duty_cycle_percent ~frequency_hz () ]
;;

let%expect_test "what the counter search finds" =
  printf "  requested   m/n      c    vco MHz         actual         error\n";
  List.iter
    [ 25_000_000, "VGA 640x480 at 25 MHz, the frequency monitors tolerate"
    ; 25_175_000, "VGA 640x480, the exact pixel clock"
    ; 40_000_000, "SVGA 800x600"
    ; 65_000_000, "XGA 1024x768"
    ; 10_000_000, "the ADC's clock"
    ; 100_000_000, "twice the reference"
    ; 33_333_333, "a repeating decimal"
    ]
    ~f:(fun (frequency_hz, what) ->
      let config = single frequency_hz in
      printf
        "%11d  %3d/%-3d %4d %10.3f %14.3f  %+8.3f ppm  %s\n"
        frequency_hz
        (Pll.Config.multiply_by config)
        (Pll.Config.divide_by config)
        (List.hd_exn (Pll.Config.post_scale_counters config))
        (Pll.Config.vco_hz config /. 1e6)
        (List.hd_exn (Pll.Config.actual_frequencies_hz config))
        (List.hd_exn (Pll.Config.error_ppm config))
        what);
  [%expect
    {|
    requested   m/n      c    vco MHz         actual         error
     25000000   12/1     24    600.000   25000000.000    +0.000 ppm  VGA 640x480 at 25 MHz, the frequency monitors tolerate
     25175000  145/8     36    906.250   25173611.111   -55.169 ppm  VGA 640x480, the exact pixel clock
     40000000   12/1     15    600.000   40000000.000    +0.000 ppm  SVGA 800x600
     65000000   13/1     10    650.000   65000000.000    +0.000 ppm  XGA 1024x768
     10000000   12/1     60    600.000   10000000.000    +0.000 ppm  the ADC's clock
    100000000   12/1      6    600.000  100000000.000    +0.000 ppm  twice the reference
     33333333   38/3     19    633.333   33333333.333    +0.010 ppm  a repeating decimal
    |}]
;;

let%expect_test "the ranges the search works inside" =
  print_s
    [%message
      ""
        ~input:(Pll.input_range_hz : int * int)
        ~pfd:(Pll.Config.pfd_range_hz : int * int)
        ~vco:(Pll.Config.vco_range_hz : int * int)];
  [%expect
    {|
    ((input (5000000 472500000)) (pfd (5000000 325000000))
     (vco (600000000 1300000000)))
    |}]
;;

let%expect_test "a derived clock is a Clock.t, so timing can be taken from it" =
  let config = single 25_175_000 in
  print_s [%sexp (Pll.Config.output_clocks config : Clock.t list)];
  (* What a design on the derived domain passes to the helpers that need a
     frequency. *)
  print_s
    [%sexp
      (Clock.cycles_of_span_exn
         (List.hd_exn (Pll.Config.output_clocks config))
         (Time_ns.Span.of_us 1.)
       : int)];
  [%expect
    {|
    (((name pll_clk0) (port pll_clk0) (frequency_hz 25173611)))
    25
    |}]
;;

let%expect_test "what a config refuses" =
  let show outputs =
    match Pll.Config.create ~input:clk50 ~outputs () with
    | Ok _ -> print_endline "accepted"
    | Error error -> print_s [%sexp (error : Error.t)]
  in
  let at frequency_hz = Pll.Output.create ~frequency_hz () in
  show [];
  show (List.init 6 ~f:(fun index -> at (10_000_000 + index)));
  show [ at 1 ];
  show [ Pll.Output.create ~frequency_hz:25_000_000 ~duty_cycle_percent:0 () ];
  (* Two outputs off one VCO, and no VCO frequency divides to both. Asking for them
     separately would give two configs that each look fine and cannot both be built. *)
  show [ at 25_175_000; at 75_000_000 ];
  (match
     Pll.Config.create
       ~input:{ Clock.name = "slow"; port = "slow"; frequency_hz = 1_000_000 }
       ~outputs:[ at 25_000_000 ]
       ()
   with
   | Ok _ -> print_endline "accepted"
   | Error error -> print_s [%sexp (error : Error.t)]);
  [%expect
    {|
    ("A PLL needs at least one output clock"
     (input ((name clk50) (port clock_50) (frequency_hz 50000000))))
    ("This PLL has fewer output clocks than were asked for" (primitive altpll)
     (requested 6) (max_outputs 5))
    ("No PLL counters reach these frequencies within the tolerance"
     (reference_hz 50000000)
     (closest
      (((requested_hz 1) (closest_hz 1171875) (error_ppm 1171874000000))))
     (tolerance_ppm 100)
     (hint "raise [tolerance_ppm], or ask for a frequency the VCO divides to"))
    ("A PLL duty cycle is a percentage between 1 and 99" (requested 0))
    ("No PLL counters reach these frequencies within the tolerance"
     (reference_hz 50000000)
     (closest
      (((requested_hz 25175000) (closest_hz 25084175.084175084)
        (error_ppm -3607.7424359450333))
       ((requested_hz 75000000) (closest_hz 75252525.252525255)
        (error_ppm 3367.0033670034013))))
     (tolerance_ppm 100)
     (hint "raise [tolerance_ppm], or ask for a frequency the VCO divides to"))
    ("This PLL will not lock to that input frequency" (primitive altpll)
     (input ((name slow) (port slow) (frequency_hz 1000000))) (lowest_hz 5000000)
     (highest_hz 472500000))
    |}]
;;

let%expect_test "the tolerance is what turns a miss into an error" =
  let show tolerance_ppm =
    match
      Pll.Config.create
        ~tolerance_ppm
        ~input:clk50
        ~outputs:[ Pll.Output.create ~frequency_hz:25_175_000 () ]
        ()
    with
    | Ok config -> print_s [%sexp (Pll.Config.error_ppm config : float list)]
    | Error error -> print_s [%sexp (error : Error.t)]
  in
  show 100;
  show 1;
  [%expect
    {|
    (-55.169369965762108)
    ("No PLL counters reach these frequencies within the tolerance"
     (reference_hz 50000000)
     (closest
      (((requested_hz 25175000) (closest_hz 25173611.111111112)
        (error_ppm -55.169369965762108))))
     (tolerance_ppm 1)
     (hint "raise [tolerance_ppm], or ask for a frequency the VCO divides to"))
    |}]
;;

let%expect_test "the parameters the megafunction is given" =
  let config =
    config
      [ Pll.Output.create ~frequency_hz:25_000_000 ()
      ; Pll.Output.create ~frequency_hz:100_000_000 ~phase_degrees:(-90.) ()
      ]
  in
  List.iter (Pll.Config.parameters config) ~f:(fun { Parameter.name; value } ->
    printf
      "%-24s %s\n"
      (Parameter_name.to_string name)
      (match value with
       | Int value -> Int.to_string value
       | String value -> value
       | value -> Sexp.to_string [%sexp (value : Parameter.Value.t)]));
  [%expect
    {|
    intended_device_family   MAX 10
    lpm_type                 altpll
    operation_mode           NORMAL
    pll_type                 AUTO
    bandwidth_type           AUTO
    compensate_clock         CLK0
    self_reset_on_loss_lock  OFF
    inclk0_input_frequency   20000
    width_clock              5
    port_inclk0              PORT_USED
    port_inclk1              PORT_UNUSED
    port_areset              PORT_USED
    port_locked              PORT_USED
    port_clk0                PORT_USED
    port_clk1                PORT_USED
    port_clk2                PORT_UNUSED
    port_clk3                PORT_UNUSED
    port_clk4                PORT_UNUSED
    clk0_multiply_by         1
    clk0_divide_by           2
    clk0_duty_cycle          50
    clk0_phase_shift         0
    clk1_multiply_by         2
    clk1_divide_by           1
    clk1_duty_cycle          50
    clk1_phase_shift         -2500
    |}]
;;

(* The instantiation with everything a design does not connect left alone. Hardcaml
   names the ports and the parameters, so this is the place to read what Quartus is
   actually handed. *)
let%expect_test "the instantiation in the generated Verilog" =
  let scope = Scope.create ~flatten_design:false () in
  let pll =
    Pll.create
      ~instance:"pixel_pll"
      scope
      (single 25_175_000)
      ~clock:(input "clock" 1)
      ~areset:(input "areset" 1)
  in
  Rtl.print
    Verilog
    (Circuit.create_exn
       ~name:"probe"
       [ output "pixel_clock" (List.hd_exn pll.clocks); output "locked" pll.locked ]);
  [%expect
    {|
    module probe (
        areset,
        clock,
        pixel_clock,
        locked
    );

        input areset;
        input clock;
        output pixel_clock;
        output locked;

        wire _9;
        wire gnd;
        wire [1:0] _6;
        wire [5:0] _8;
        wire [4:0] _10;
        wire _11;
        assign _9 = _8[5:5];
        assign gnd = 1'b0;
        assign _6 = { gnd,
                      clock };
        altpll
            #( .intended_device_family("MAX 10"),
               .lpm_type("altpll"),
               .operation_mode("NORMAL"),
               .pll_type("AUTO"),
               .bandwidth_type("AUTO"),
               .compensate_clock("CLK0"),
               .self_reset_on_loss_lock("OFF"),
               .inclk0_input_frequency(20000),
               .width_clock(5),
               .port_inclk0("PORT_USED"),
               .port_inclk1("PORT_UNUSED"),
               .port_areset("PORT_USED"),
               .port_locked("PORT_USED"),
               .port_clk0("PORT_USED"),
               .port_clk1("PORT_UNUSED"),
               .port_clk2("PORT_UNUSED"),
               .port_clk3("PORT_UNUSED"),
               .port_clk4("PORT_UNUSED"),
               .clk0_multiply_by(145),
               .clk0_divide_by(288),
               .clk0_duty_cycle(50),
               .clk0_phase_shift("0") )
            pixel_pll
            ( .inclk(_6),
              .areset(areset),
              .locked(_8[5:5]),
              .clk(_8[4:0]) );
        assign _10 = _8[4:0];
        assign _11 = _10[0:0];
        assign pixel_clock = _11;
        assign locked = _9;

    endmodule
    |}]
;;

(* The design used below and, unchanged, on a real board: a counter on the pixel clock,
   held in reset until the PLL locks. *)
let pixel_counter scope (i : Signal.t Board.I.t) =
  let pll = Pll.create scope (single 25_175_000) ~clock:i.clock ~areset:i.clear in
  let pixel_clock = List.hd_exn pll.clocks in
  let pixel_clear =
    Reset.synchronize (module Attribute) ~clock:pixel_clock ~locked:pll.locked
  in
  let spec = Reg_spec.create () ~clock:pixel_clock ~clear:pixel_clear in
  { Board.empty_output with
    leds = reg_fb spec ~enable:vdd ~width:De10_lite.num_leds ~f:(fun count -> count +:. 1)
  }
;;

(* The failure this prevents is a design that meets timing on a domain nobody analysed.
   Asserting on the [Sdc.t] rather than on the text is the point: a design cannot
   instantiate a PLL without the constraint arriving. *)
let%expect_test "a PLL declares itself to the timing analyser" =
  let _circuit, _scope, build_inputs = Board.Rtl_generator.circuit pixel_counter in
  print_s [%sexp (Build_inputs.sdc_constraints build_inputs : Sdc.t list)];
  print_endline
    (if
       List.mem
         (Build_inputs.sdc_constraints build_inputs)
         Sdc.Derive_pll_clocks
         ~equal:Sdc.equal
     then "derive_pll_clocks is in the project"
     else "the derived domain would go unanalysed");
  [%expect
    {|
    (Derive_pll_clocks)
    derive_pll_clocks is in the project
    |}]
;;

let%expect_test "and it reaches the .sdc in the right order" =
  let _circuit, _scope, build_inputs = Board.Rtl_generator.circuit pixel_counter in
  print_string (Board.Constraints.sdc ~build_inputs ());
  [%expect
    {|
    # Timing constraints for the DE10-Lite.
    # Generated by quartzite. Do not edit; edit the board definition instead.

    create_clock -name clk50 -period 20.000 [get_ports clock_50]
    create_clock -name clk50_2 -period 20.000 [get_ports clock2_50]
    create_clock -name adc_clk -period 100.000 [get_ports clock_adc_10]
    derive_pll_clocks
    derive_clock_uncertainty

    set_clock_groups -asynchronous -group {clk50} -group {clk50_2} -group {adc_clk}

    set_false_path -from [get_ports {sw[*] key[*]}] -to [all_registers]
    set_false_path -from * -to [get_ports {ledr[*] hex0[*] hex1[*] hex2[*] hex3[*] hex4[*] hex5[*]}]
    |}]
;;

(* Cyclesim has no model for a vendor primitive, so without one of our own a design with a
   PLL in it could not be simulated at all. What the model reproduces is [locked] arriving
   late; the derived clock is the reference clock, since a simulation has one clock. *)
let%expect_test "a design with a PLL still simulates" =
  let sim = Board.Sim.create pixel_counter in
  (* [release_reset] clocks through the power-on counter, which is also the PLL's areset,
     so the lock delay starts from here. The counter stays at zero until [locked] is high
     and the two synchroniser stages have released it, which is the behaviour
     [Reset.synchronize] exists for and the reason it is not a counter. *)
  Board.Sim.release_reset sim;
  printf "cycles after reset  leds\n";
  List.iter (List.range 0 14) ~f:(fun cycle ->
    printf "%13d       %d\n" cycle (Bits.to_int (Board.Sim.Physical.leds sim));
    Board.Sim.cycles sim 1);
  [%expect
    {|
    cycles after reset  leds
                0       0
                1       0
                2       0
                3       0
                4       0
                5       0
                6       0
                7       0
                8       0
                9       0
               10       1
               11       2
               12       3
               13       4
    |}]
;;
