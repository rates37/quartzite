open! Core
open Hardcaml
open Quartzite
module De10_lite = Quartzite_de10_lite.De10_lite
module Board = Design.Make (De10_lite)
open Board

let switches_to_leds (i : Signal.t I.t) = { empty_output with leds = i.switches }

let switches_to_display (i : Signal.t I.t) =
  let glyph = Seven_segment.of_hex_nibble (Signal.select i.switches 3 0) in
  { empty_output with seven_segment = glyph :: List.tl_exn empty_output.seven_segment }
;;

let%expect_test "switches drive the LEDs" =
  let sim = Sim.create_simple switches_to_leds in
  Sim.release_reset sim;
  Sim.set_switches sim 0b0101010101;
  Sim.cycles sim 1;
  print_string (Sim.to_string sim);
  [%expect
    {|
    SW    ▼▲▼▲▼▲▼▲▼▲      LEDR  ○●○●○●○●○●
    KEY   [ ] [ ]         HEX   [ ][ ][ ][ ][ ][ ]
    |}]
;;

let%expect_test "a display reads back as a character" =
  let sim = Sim.create_simple switches_to_display in
  Sim.release_reset sim;
  List.iter [ 0x0; 0x4; 0x9; 0xF ] ~f:(fun value ->
    Sim.set_switches sim value;
    Sim.cycles sim 1;
    printf
      "sw=%X -> displays %s\n"
      value
      (Sim.displays sim
       |> Array.map ~f:(function
         | Some character -> Printf.sprintf "%C" character
         | None -> "unreadable")
       |> Array.to_list
       |> String.concat ~sep:" "));
  [%expect
    {|
    sw=0 -> displays '0' ' ' ' ' ' ' ' ' ' '
    sw=4 -> displays '4' ' ' ' ' ' ' ' ' ' '
    sw=9 -> displays '9' ' ' ' ' ' ' ' ' ' '
    sw=F -> displays 'F' ' ' ' ' ' ' ' ' ' '
    |}]
;;

let%expect_test "keys read as pressed whatever the board's wiring does" =
  let sim = Sim.create_simple switches_to_leds in
  Sim.release_reset sim;
  let show what =
    printf "%-16s physical key = 0b%s\n" what (Bits.to_bstr (Sim.Physical.keys sim))
  in
  show "at rest";
  Sim.press sim 0;
  show "key 0 pressed";
  Sim.press sim 1;
  show "both pressed";
  Sim.release sim 0;
  show "key 0 released";
  printf "keys_active_low = %b\n" De10_lite.keys_active_low;
  print_string (Sim.to_string sim);
  [%expect
    {|
    at rest          physical key = 0b11
    key 0 pressed    physical key = 0b10
    both pressed     physical key = 0b00
    key 0 released   physical key = 0b01
    keys_active_low = true
    SW    ▼▼▼▼▼▼▼▼▼▼      LEDR  ○○○○○○○○○○
    KEY   [*] [ ]         HEX   [ ][ ][ ][ ][ ][ ]
    |}]
;;

let%expect_test "reset is not run for you" =
  let counter (i : Signal.t I.t) =
    let count =
      Utilities.free_running_counter
        ~clock:i.clock
        ~clear:i.clear
        ~enable:Signal.vdd
        ~width:num_leds
    in
    { empty_output with leds = count }
  in
  let sim = Sim.create_simple counter in
  let show what =
    printf "%-22s leds = 0b%s\n" what (Bits.to_bstr (Sim.Physical.leds sim))
  in
  Sim.cycles sim 5;
  show "5 cycles, still reset";
  Sim.release_reset sim;
  show "after release_reset";
  Sim.cycles sim 3;
  show "3 more cycles";
  [%expect
    {|
    5 cycles, still reset  leds = 0b0000000000
    after release_reset    leds = 0b0000000110
    3 more cycles          leds = 0b0000001001
    |}]
;;

let%expect_test "[elapse] converts time to cycles against the board clock" =
  let counter (i : Signal.t I.t) =
    { empty_output with
      leds =
        Utilities.free_running_counter
          ~clock:i.clock
          ~clear:i.clear
          ~enable:Signal.vdd
          ~width:num_leds
    }
  in
  let sim = Sim.create_simple counter in
  Sim.release_reset sim;
  Sim.elapse sim (Time_ns.Span.of_us 1.0);
  printf "after 1us: leds = %d\n" (Bits.to_int (Sim.Physical.leds sim));
  [%expect {| after 1us: leds = 51 |}]
;;

let%expect_test "[elapse] counts in the clock given to [create ~clock]" =
  let counter (i : Signal.t I.t) =
    { empty_output with
      leds =
        Utilities.free_running_counter
          ~clock:i.clock
          ~clear:i.clear
          ~enable:Signal.vdd
          ~width:num_leds
    }
  in
  let slow = { primary_clock with frequency_hz = 200 } in
  let sim = Sim.create_simple ~clock:slow counter in
  Sim.release_reset sim;
  Sim.elapse sim (Time_ns.Span.of_sec 1.0);
  printf
    "after 1s at %d Hz: leds = %d\n"
    slow.frequency_hz
    (Bits.to_int (Sim.Physical.leds sim));
  [%expect {| after 1s at 200 Hz: leds = 201 |}]
;;

let%expect_test "[set_switches] refuses a value that does not fit" =
  let sim = Sim.create_simple switches_to_leds in
  Sim.release_reset sim;
  List.iter [ 0b1111111111; 0b10000000000; -1 ] ~f:(fun value ->
    match Sim.set_switches sim value with
    | () ->
      printf
        "%d: accepted, switches now %s\n"
        value
        (Bits.to_bstr (Sim.Physical.switches sim))
    | exception exn -> printf "%d: %s\n" value (Exn.to_string exn));
  [%expect
    {|
    1023: accepted, switches now 1111111111
    1024: ("Switch value does not fit this board" (value 1024) (switches 10)
      (largest 1023))
    -1: ("Switch value does not fit this board" (value -1) (switches 10)
      (largest 1023))
    |}]
;;

let%expect_test "the decimal point survives the round trip" =
  let with_point (i : Signal.t I.t) =
    let glyph =
      Seven_segment.with_decimal_point
        (Seven_segment.of_hex_nibble (Signal.select i.switches 3 0))
        (Signal.select i.switches 9 9)
    in
    { empty_output with seven_segment = glyph :: List.tl_exn empty_output.seven_segment }
  in
  let sim = Sim.create_simple with_point in
  Sim.release_reset sim;
  List.iter [ false; true ] ~f:(fun point ->
    Sim.set_switches sim (0x4 lor if point then 1 lsl 9 else 0);
    Sim.cycles sim 1;
    let port = Sim.Physical.display sim 0 in
    printf
      "point=%-5b -> reads %s, point %s\n"
      point
      (match (Sim.displays sim).(0) with
       | Some character -> Printf.sprintf "%C" character
       | None -> "unreadable")
      (if Seven_segment.decimal_point_is_lit port then "on" else "off"));
  [%expect
    {|
    point=false -> reads '4', point off
    point=true  -> reads '4', point on
    |}]
;;

let%expect_test "asking for a switch or display the board hasn't got" =
  let sim = Sim.create_simple switches_to_leds in
  List.iter
    [ ("switch 10", fun () -> Sim.set_switch sim 10 true)
    ; ("display 6", fun () -> ignore (Sim.Physical.display sim 6 : Bits.t))
    ]
    ~f:(fun (what, f) ->
      match f () with
      | () -> printf "%s: no error\n" what
      | exception exn -> printf "%s: %s\n" what (Exn.to_string exn));
  [%expect
    {|
    switch 10: ("No such input on this board" (index 10) (available 10))
    display 6: ("No such display on this board" (index 6) (available 6))
    |}]
;;

let%expect_test "a waveform is recorded only when asked for" =
  let without = Sim.create_simple switches_to_leds in
  let with_waves = Sim.create_simple ~waves:true switches_to_leds in
  Sim.cycles with_waves 2;
  printf "default: %b\n" (Option.is_some (Sim.waveform without));
  printf "~waves:true: %b\n" (Option.is_some (Sim.waveform with_waves));
  [%expect
    {|
    default: false
    ~waves:true: true
    |}]
;;

let%expect_test "a VCD, and what it takes to get one" =
  let without = Sim.create_simple switches_to_leds in
  (match Sim.save_vcd without ~file:"/dev/null" with
   | () -> print_endline "no error"
   | exception exn -> print_endline (Exn.to_string exn));
  let sim = Sim.create_simple ~waves:true switches_to_leds in
  Sim.release_reset sim;
  Sim.set_switches sim 0b0000000011;
  Sim.cycles sim 4;
  let file = Filename_unix.temp_file "quartzite" ".vcd" in
  Sim.save_vcd sim ~file;
  let lines = In_channel.read_lines file in
  Core_unix.unlink file;
  List.filter lines ~f:(fun line ->
    String.is_prefix line ~prefix:"$var" || String.is_prefix line ~prefix:"$timescale")
  |> List.iter ~f:print_endline;
  let times =
    List.filter_map lines ~f:(fun line ->
      Option.try_with (fun () -> Int.of_string (String.chop_prefix_exn line ~prefix:"#")))
  in
  printf
    "\n%d timestamps, %d ps apart, last at %d ps\n"
    (List.length times)
    (List.nth_exn times 2 - List.nth_exn times 0)
    (List.last_exn times);
  [%expect
    {|
    ("This simulation recorded no waveform, so there is nothing to write"
      (hint "pass [~waves:true] to [create]"))
    $timescale 1ps $end
    $var wire 1 ! clock_50 $end
    $var wire 16 " arduino_io_o $end
    $var wire 16 # arduino_io_oe $end
    $var wire 13 $ dram_addr $end
    $var wire 2 % dram_ba $end
    $var wire 1 & dram_cas_n $end
    $var wire 1 ' dram_cke $end
    $var wire 1 ( dram_clk $end
    $var wire 1 ) dram_cs_n $end
    $var wire 16 * dram_dq_o $end
    $var wire 16 + dram_dq_oe $end
    $var wire 2 , dram_dqm $end
    $var wire 1 - dram_ras_n $end
    $var wire 1 . dram_we_n $end
    $var wire 1 / g_sensor_cs_n $end
    $var wire 1 0 g_sensor_sclk $end
    $var wire 1 1 g_sensor_sdi $end
    $var wire 36 2 gpio_o $end
    $var wire 36 3 gpio_oe $end
    $var wire 8 4 hex0 $end
    $var wire 8 5 hex1 $end
    $var wire 8 6 hex2 $end
    $var wire 8 7 hex3 $end
    $var wire 8 8 hex4 $end
    $var wire 8 9 hex5 $end
    $var wire 10 : ledr $end
    $var wire 10 ; sw $end
    $var wire 4 < vga_b $end
    $var wire 4 = vga_g $end
    $var wire 1 > vga_hs $end
    $var wire 4 ? vga_r $end
    $var wire 1 @ vga_vs $end

    520 timestamps, 20000 ps apart, last at 5190000 ps
    |}]
;;

(* A board with one peripheral output and one peripheral input, so a model has something to
   read and something to drive. Neither port has a pin: the board is only simulated. *)
module Loopback = struct
  module I = struct
    type 'a t = { rx : 'a } [@@deriving hardcaml]
  end

  module O = struct
    type 'a t = { tx : 'a } [@@deriving hardcaml]
  end

  let pin_groups = []
  let sdc_constraints = []
  let tristate_ports = []
end

module Loopback_de10_lite = Quartzite.Board.Make (struct
    include De10_lite
    module Peripherals = Loopback
  end)

module Loopback_board = Design.Make (Loopback_de10_lite)

(* [tx] follows switch 0 and LED 0 is [rx] through a register. *)
let echo (i : Signal.t Loopback_board.I.t) =
  let open Signal in
  { Loopback_board.empty_output with
    leds = uresize (reg (Reg_spec.create ~clock:i.clock ()) i.peripherals.rx) num_leds
  ; peripherals = { tx = select i.switches 0 0 }
  }
;;

let mirror (outputs : Bits.t ref Loopback.O.t) (inputs : Bits.t ref Loopback.I.t) =
  inputs.rx := !(outputs.tx)
;;

let%expect_test "a model mirrors a peripheral output back to an input" =
  let module Sim = Loopback_board.Sim in
  let run ~attached =
    let sim = Sim.create_simple echo in
    if attached then Sim.attach sim mirror;
    Sim.release_reset sim;
    Sim.set_switch sim 0 true;
    printf "%s:" (if attached then "attached" else "detached");
    for _ = 1 to 3 do
      Sim.cycles sim 1;
      printf
        " tx=%s rx=%s led0=%b;"
        (Bits.to_bstr !((Sim.Physical.peripheral_outputs sim).tx))
        (Bits.to_bstr !((Sim.Physical.peripheral_inputs sim).rx))
        (Sim.leds sim).(0)
    done;
    print_endline ""
  in
  run ~attached:false;
  run ~attached:true;
  [%expect
    {|
    detached: tx=1 rx=0 led0=false; tx=1 rx=0 led0=false; tx=1 rx=0 led0=false;
    attached: tx=1 rx=0 led0=false; tx=1 rx=1 led0=true; tx=1 rx=1 led0=true;
    |}]
;;

let%expect_test "models run in the order attached, and what they drive is recorded" =
  let module Sim = Loopback_board.Sim in
  let sim = Sim.create_simple echo in
  Sim.attach sim (fun _ _ -> print_string "first ");
  Sim.attach sim (fun outputs inputs ->
    print_endline "second";
    mirror outputs inputs);
  Sim.set_switch sim 0 true;
  Sim.cycles sim 2;
  (Sim.stimulus sim).changes
  |> List.filter ~f:(fun (change : Vendor_sim.Stimulus.change) ->
    String.equal change.port "rx")
  |> List.iter ~f:(fun (change : Vendor_sim.Stimulus.change) ->
    printf "cycle %d: rx <- %s\n" change.cycle (Bits.to_bstr change.value));
  [%expect
    {|
    first second
    first second
    cycle 1: rx <- 1
    |}]
;;

(* LEDR4:0 count cycles from the design's clear. LEDR9:5 show SW4:0. *)
let count_and_switches (i : Signal.t I.t) =
  let count =
    Utilities.free_running_counter
      ~clock:i.clock
      ~clear:i.clear
      ~enable:Signal.vdd
      ~width:5
  in
  { empty_output with leds = Signal.concat_msb [ Signal.select i.switches 4 0; count ] }
;;

let%expect_test "reset clears the design and keeps the switches" =
  let sim = Sim.create_simple count_and_switches in
  let show what =
    let leds = Hardware_shared.Shared.leds_as_int (Sim.leds sim) in
    printf
      "%-22s count=%2d switches=0b%s\n"
      what
      (leds land 0x1F)
      (Bits.to_bstr (Bits.of_int ~width:5 (leds lsr 5)))
  in
  Sim.release_reset sim;
  Sim.set_switches sim 0b10110;
  Sim.cycles sim 20;
  show "running";
  Sim.reset sim;
  show "just after reset";
  Sim.cycles sim 5;
  show "5 cycles later";
  let recorded =
    (Sim.stimulus sim).changes
    |> List.map ~f:(fun change -> change.port)
    |> List.dedup_and_sort ~compare:String.compare
  in
  print_s [%message "ports in the stimulus" (recorded : string list)];
  [%expect
    {|
    running                count=21 switches=0b10110
    just after reset       count= 1 switches=0b10110
    5 cycles later         count= 6 switches=0b10110
    ("ports in the stimulus" (recorded (sw)))
    |}]
;;

let%expect_test "reset on a design that never reads its clear does nothing" =
  let sim = Sim.create_simple switches_to_leds in
  Sim.release_reset sim;
  Sim.set_switches sim 0b11;
  Sim.reset sim;
  printf "leds=0x%x\n" (Hardware_shared.Shared.leds_as_int (Sim.leds sim));
  [%expect {| leds=0x3 |}]
;;
