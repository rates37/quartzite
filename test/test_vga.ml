open! Core
open Hardcaml
open Quartzite
module Vga = Quartzite_drivers.Vga
module Timing = Vga.Timing

(* A mode small enough to print: 4x3 pixels, with every porch and pulse a pixel or two. *)
let tiny =
  { Timing.h_visible = 4
  ; h_front = 1
  ; h_sync = 2
  ; h_back = 1
  ; h_sync_positive = false
  ; v_visible = 3
  ; v_front = 1
  ; v_sync = 1
  ; v_back = 1
  ; v_sync_positive = true
  ; pixel_clock_hz = 1e6
  }
;;

let%expect_test "the raster of a small mode, one character per pixel" =
  let module R = Vga.Raster in
  let clock = Signal.input "clock" 1 in
  let clear = Signal.input "clear" 1 in
  let raster = Vga.raster ~clock ~clear tiny in
  let circuit =
    Circuit.create_exn
      ~name:"raster"
      (R.to_list (R.map2 R.port_names raster ~f:Signal.output))
  in
  let sim = Cyclesim.create circuit in
  let port name = !(Cyclesim.out_port sim name) |> Bits.to_bool in
  let total = Timing.h_total tiny * Timing.v_total tiny in
  (* From the reset value until the start of the next frame and then one more frame. *)
  let rows = ref [] in
  let row = Buffer.create 8 in
  let printing = ref false in
  for _ = 1 to 2 * total do
    Cyclesim.cycle sim;
    if port "start_of_frame" then printing := true;
    if !printing && port "start_of_line" && Buffer.length row > 0
    then (
      rows := Buffer.contents row :: !rows;
      Buffer.clear row);
    if !printing
    then
      Buffer.add_char
        row
        (match port "active", not (port "hs"), port "vs" with
         | true, _, _ -> '#'
         | false, true, true -> 'B'
         | false, true, false -> 'h'
         | false, false, true -> 'v'
         | false, false, false -> '.')
  done;
  List.rev !rows |> List.iter ~f:print_endline;
  [%expect
    {|
    ####.hh.
    ####.hh.
    ####.hh.
    .....hh.
    .....BBv
    vvvvvhh.
    |}]
;;

module Ladder = Quartzite_de10_lite.Peripherals.Vga
module Dac = Quartzite_de2_115.Peripherals.Vga

(* The DE10-Lite's VGA pins as a circuit of their own on [design_timing], with a monitor
   for [monitor_timing] on its outputs. Both default to [tiny]. Runs [cycles] cycles and
   returns the monitor. *)
let monitor_tiny ?latency ?(design_timing = tiny) ?(monitor_timing = tiny) ~cycles pixel =
  let clock = Signal.input "clock" 1 in
  let clear = Signal.input "clear" 1 in
  let spec = Clock.{ name = "pixel"; port = "clock"; frequency_hz = 1_000_000 } in
  let pixel_clock =
    Vga.Pixel_clock.of_domain (Domain.create ~clock ~clear ~spec) design_timing
  in
  let o = Ladder.create ?latency pixel_clock ~pixel in
  let circuit =
    Circuit.create_exn
      ~name:"vga"
      (Ladder.O.to_list (Ladder.O.map2 Ladder.O.port_names o ~f:Signal.output))
  in
  let sim = Cyclesim.create circuit in
  let pins = Ladder.O.map Ladder.O.port_names ~f:(Cyclesim.out_port sim) in
  let monitor = Ladder.Sim.monitor monitor_timing in
  Cyclesim.in_port sim "clear" := Bits.vdd;
  Cyclesim.cycle sim;
  Cyclesim.in_port sim "clear" := Bits.gnd;
  for _ = 1 to cycles do
    Ladder.Sim.model monitor pins;
    Cyclesim.cycle sim
  done;
  monitor
;;

(* A frame from the monitor, one character per pixel: the red channel's top hex digit. *)
let print_frame monitor n =
  let ppm = Ladder.Sim.ppm monitor n in
  let body = String.drop_prefix ppm (String.length "P6\n4 3\n255\n") in
  for row = 0 to tiny.v_visible - 1 do
    print_endline
      (String.init tiny.h_visible ~f:(fun column ->
         let red = Char.to_int body.[3 * ((row * tiny.h_visible) + column)] in
         Char.of_int_exn (Char.to_int (Printf.sprintf "%x" (red lsr 4)).[0])))
  done
;;

(* Each pixel's red level is its position, 0 to 11, so a pixel out of place shows. *)
let numbered ~x ~y =
  let open Signal in
  let index = uresize ((y *: of_int ~width:3 4) +: uresize x 6) 4 in
  { Ladder.Rgb.r = index; g = zero 4; b = zero 4 }
;;

let%expect_test "the monitor finds each pixel from the sync pulses" =
  let frame = Timing.h_total tiny * Timing.v_total tiny in
  let monitor = monitor_tiny ~cycles:(3 * frame) numbered in
  printf "frames: %d\n" (Ladder.Sim.num_frames monitor);
  print_frame monitor 0;
  [%expect
    {|
    frames: 3
    0123
    4567
    89ab
    |}]
;;

(* Runs a design on [design_timing] against a monitor for [tiny] for three frames, and
   prints what the monitor raises. *)
let print_sync_error design_timing =
  match
    monitor_tiny
      ~design_timing
      ~cycles:(3 * Timing.h_total tiny * Timing.v_total tiny)
      numbered
  with
  | (_ : Ladder.Sim.t) -> print_endline "no exception"
  | exception exn -> print_endline (Exn.to_string exn)
;;

let%expect_test "with the wrong horizontal sync polarity, the pulses are the wrong width" =
  (* The monitor takes the gaps between pulses for the pulses. *)
  print_sync_error { tiny with h_sync_positive = true };
  [%expect
    {|
    ("The VGA sync timing differs from the mode"
      (what "cycles in a horizontal pulse") (measured 6) (expected 2) (cycle 9))
    |}]
;;

let%expect_test "a back porch a pixel too long makes each line a pixel too long" =
  print_sync_error { tiny with h_back = tiny.h_back + 1 };
  [%expect
    {|
    ("The VGA sync timing differs from the mode"
      (what "cycles between horizontal pulses") (measured 9) (expected 8)
      (cycle 10))
    |}]
;;

let%expect_test "a back porch a line too long makes each frame a line too long" =
  print_sync_error { tiny with v_back = tiny.v_back + 1 };
  [%expect
    {|
    ("The VGA sync timing differs from the mode"
      (what "lines between vertical pulses") (measured 7) (expected 6)
      (cycle 57))
    |}]
;;

let%expect_test "with a pixel latency, the first pulse after reset is still the mode's" =
  (* The sync pins pass through [latency] more registers. If those cleared to 0, the
     horizontal pins would show an active pulse for two cycles after reset, run on into
     the first real one, and the monitor would raise. *)
  let frame = Timing.h_total tiny * Timing.v_total tiny in
  let monitor = monitor_tiny ~latency:2 ~cycles:(3 * frame) numbered in
  printf "frames: %d\n" (Ladder.Sim.num_frames monitor);
  [%expect {| frames: 3 |}]
;;

let%expect_test "a pixel colour of the wrong width raises" =
  (match
     monitor_tiny ~cycles:1 (fun ~x:_ ~y:_ ->
       (* The DE2-115's 8-bit colour on the DE10-Lite's 4-bit DAC. *)
       let colour = Dac.of_rgb24 0 in
       { Ladder.Rgb.r = colour.r; g = colour.g; b = colour.b })
   with
   | _ -> print_endline "no exception"
   | exception exn -> print_endline (Exn.to_string exn));
  [%expect
    {|
    ("A VGA pixel colour has the wrong widths" (widths ((r 8) (g 8) (b 8)))
      (expected ((r 4) (g 4) (b 4))))
    |}]
;;

let%expect_test "[of_rgb24] on each board's DAC" =
  let show name rgb =
    printf
      "%-10s %s\n"
      name
      (List.map rgb ~f:(fun channel ->
         Signal.to_constant channel |> Constant.to_hex_string ~signedness:Unsigned)
       |> String.concat ~sep:" ")
  in
  List.iter [ 0xff8000; 0x123456 ] ~f:(fun colour ->
    let ladder = Ladder.of_rgb24 colour in
    let dac = Dac.of_rgb24 colour in
    printf "%06x\n" colour;
    show "  4 bits" [ ladder.r; ladder.g; ladder.b ];
    show "  8 bits" [ dac.r; dac.g; dac.b ]);
  [%expect
    {|
    ff8000
      4 bits   f 8 0
      8 bits   ff 80 00
    123456
      4 bits   1 3 5
      8 bits   12 34 56
    |}]
;;

let show_sdc ~sdc =
  String.split_lines sdc
  |> List.filter ~f:(fun line ->
    List.exists [ "vga"; "pll"; "clock_groups" ] ~f:(fun word ->
      String.is_substring line ~substring:word))
  |> List.iter ~f:print_endline
;;

let%expect_test "the constraints on the DE10-Lite: a resistor ladder" =
  let open Vga_bars_de10_lite.Vga_bars.Board in
  let _, _, build_inputs = Rtl_generator.circuit Vga_bars_de10_lite.Vga_bars.create in
  show_sdc ~sdc:(Constraints.sdc ~build_inputs ());
  [%expect
    {|
    derive_pll_clocks
    set_clock_groups -asynchronous -group {clk50} -group {*vga_pll|auto_generated|pll1|clk[0]}
    set_output_delay -clock [get_clocks {*vga_pll|auto_generated|pll1|clk[0]}] -min 0.000 [get_ports {vga_r[*] vga_g[*] vga_b[*] vga_hs vga_vs}]
    set_output_delay -clock [get_clocks {*vga_pll|auto_generated|pll1|clk[0]}] -max 19.861 [get_ports {vga_r[*] vga_g[*] vga_b[*] vga_hs vga_vs}]
    |}]
;;

let%expect_test "the constraints on the DE2-115: an ADV7123" =
  let open Vga_bars_de2_115.Vga_bars.Board in
  let _, _, build_inputs = Rtl_generator.circuit Vga_bars_de2_115.Vga_bars.create in
  show_sdc ~sdc:(Constraints.sdc ~build_inputs ());
  [%expect
    {|
    derive_pll_clocks
    create_generated_clock -name vga_dac_clock -source [get_pins -compatibility_mode {*vga_pll|auto_generated|pll1|clk[0]}] -invert [get_ports {vga_clk}]
    set_clock_groups -asynchronous -group {clk50} -group {*vga_pll|auto_generated|pll1|clk[0]}
    set_output_delay -clock vga_dac_clock -min -1.500 [get_ports {vga_r[*] vga_g[*] vga_b[*] vga_hs vga_vs vga_blank_n vga_sync_n}]
    set_output_delay -clock vga_dac_clock -max 0.200 [get_ports {vga_r[*] vga_g[*] vga_b[*] vga_hs vga_vs vga_blank_n vga_sync_n}]
    |}]
;;

let%expect_test "the two boards' frames differ only where 4 bits cannot show the colour" =
  let read board =
    let ppm = In_channel.read_all ("examples/vga_bars_" ^ board ^ "/frame_0000.ppm") in
    String.drop_prefix ppm (String.length "P6\n640 480\n255\n")
  in
  let ladder = read "de10_lite" in
  let dac = read "de2_115" in
  let differ = ref [] in
  String.iteri ladder ~f:(fun i byte ->
    let difference = abs (Char.to_int byte - Char.to_int dac.[i]) in
    if difference > 0 then differ := (i / 3 / 640, difference) :: !differ);
  let rows = List.map !differ ~f:fst in
  printf
    "%d channel values differ, by at most %d of 255, in rows %d to %d\n"
    (List.length !differ)
    (List.fold !differ ~init:0 ~f:(fun worst (_, d) -> Int.max worst d))
    (List.fold rows ~init:Int.max_value ~f:Int.min)
    (List.fold rows ~init:0 ~f:Int.max);
  [%expect {| 213843 channel values differ, by at most 15 of 255, in rows 360 to 478 |}]
;;
