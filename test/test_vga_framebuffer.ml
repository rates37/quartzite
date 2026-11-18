open! Core
open Hardcaml
open Quartzite
module Timing = Quartzite_drivers.Vga_timing
module Framebuffer = Quartzite_drivers.Vga_framebuffer
module Ladder = Quartzite_de10_lite.Peripherals.Vga
module Dac = Quartzite_de2_115.Peripherals.Vga
module De10_lite = Design.Make (Quartzite_de10_lite.De10_lite)
module De2_115 = Design.Make (Quartzite_de2_115.De2_115)

let clock = Signal.input "clock" 1
let clear = Signal.input "clear" 1

let pixel_clock timing =
  Quartzite_drivers.Vga.Pixel_clock.of_domain
    (Domain.create
       ~clock
       ~clear
       ~spec:{ Clock.name = "pixel"; port = "clock"; frequency_hz = 1_000_000 })
    timing
;;

(* A write port nothing drives for a framebuffer that only has to elaborate. *)
let no_writes ~width ~height ~bpp =
  { Framebuffer.Write.address = Signal.zero (Signal.address_bits_for (width * height))
  ; data = Signal.zero bpp
  ; enable = Signal.gnd
  }
;;

let%expect_test "what fits each board's block RAM, at 640x480" =
  let timing = Timing.vga_640x480_60 in
  List.iter
    [ 640, 480, 1; 320, 240, 4; 640, 480, 4; 640, 480, 8; 640, 480, 12 ]
    ~f:(fun (width, height, bpp) ->
      let result ~create =
        match create ~width ~height ~bpp with
        | Ok _ -> "fits"
        | Error error -> Error.to_string_hum error
      in
      let palette rgb24 = Array.init (1 lsl bpp) ~f:(fun _ -> rgb24 0) in
      printf
        "%dx%dx%d, %d Kbit\n  MAX 10:      %s\n  Cyclone IV E: %s\n"
        width
        height
        bpp
        (Framebuffer.bits ~width ~height ~bpp / 1024)
        (result ~create:(fun ~width ~height ~bpp ->
           Ladder.Framebuffer.create
             (module De10_lite.Device)
             (pixel_clock timing)
             ~write_clock:clock
             ~width
             ~height
             ~bpp
             ~palette:(palette Ladder.of_rgb24)
             ~write:(no_writes ~width ~height ~bpp)))
        (result ~create:(fun ~width ~height ~bpp ->
           Dac.Framebuffer.create
             (module De2_115.Device)
             (pixel_clock timing)
             ~write_clock:clock
             ~width
             ~height
             ~bpp
             ~palette:(palette Dac.of_rgb24)
             ~write:(no_writes ~width ~height ~bpp))));
  [%expect
    {|
    640x480x1, 300 Kbit
      MAX 10:      fits
      Cyclone IV E: fits
    320x240x4, 300 Kbit
      MAX 10:      fits
      Cyclone IV E: fits
    640x480x4, 1200 Kbit
      MAX 10:      fits
      Cyclone IV E: fits
    640x480x8, 2400 Kbit
      MAX 10:      ("The memory is larger than the block RAM on this device" (device 10M50)
     (family "MAX 10") (width 8) (depth 307200) (requested_bits 2457600)
     (available_bits 1677312) (blocks_needed 300) (blocks_available 182)
     (block M9K)
     (hint
      "make it smaller, put it off-chip, or build it for a part with more block RAM"))
      Cyclone IV E: fits
    640x480x12, 3600 Kbit
      MAX 10:      ("The memory is larger than the block RAM on this device" (device 10M50)
     (family "MAX 10") (width 12) (depth 307200) (requested_bits 3686400)
     (available_bits 1677312) (blocks_needed 450) (blocks_available 182)
     (block M9K)
     (hint
      "make it smaller, put it off-chip, or build it for a part with more block RAM"))
      Cyclone IV E: ("The memory is larger than the block RAM on this device" (device EP4CE115)
     (family "Cyclone IV E") (width 12) (depth 307200) (requested_bits 3686400)
     (available_bits 3981312) (blocks_needed 450) (blocks_available 432)
     (block M9K)
     (hint
      "make it smaller, put it off-chip, or build it for a part with more block RAM"))
    |}]
;;

let%expect_test "a palette of the wrong length, and a size that does not scale" =
  let try_ ~width ~height ~colours =
    match
      Ladder.Framebuffer.create
        (module De10_lite.Device)
        (pixel_clock Timing.vga_640x480_60)
        ~write_clock:clock
        ~width
        ~height
        ~bpp:2
        ~palette:(Array.init colours ~f:(fun _ -> Ladder.of_rgb24 0))
        ~write:(no_writes ~width ~height ~bpp:2)
    with
    | Ok _ -> print_endline "ok"
    | Error error -> print_s (Error.sexp_of_t error)
  in
  try_ ~width:320 ~height:240 ~colours:3;
  try_ ~width:300 ~height:240 ~colours:4;
  [%expect
    {|
    ("A framebuffer's palette has one colour per pixel value" (bpp 2)
     (expected 4) (colours 3))
    ("A framebuffer scales to the visible area by a power of two in each direction"
     (width 300) (height 240) (visible (640 480)))
    |}]
;;

let%expect_test "a write of the wrong widths" =
  (match
     Ladder.Framebuffer.create
       (module De10_lite.Device)
       (pixel_clock Timing.vga_640x480_60)
       ~write_clock:clock
       ~width:320
       ~height:240
       ~bpp:8
       ~palette:(Array.init 256 ~f:(fun _ -> Ladder.of_rgb24 0))
       ~write:{ (no_writes ~width:320 ~height:240 ~bpp:8) with data = Signal.zero 7 }
   with
   | Ok _ -> print_endline "ok"
   | Error error -> print_s (Error.sexp_of_t error));
  [%expect
    {|
    ("A framebuffer write has the wrong widths" (address 17) (data 7) (enable 1)
     (expected_address 17) (expected_data 8) (expected_enable 1))
    |}]
;;

(* Eight by four pixels on screen from a framebuffer of four by two at two bits per
   pixel. *)
let small =
  { Timing.h_visible = 8
  ; h_front = 1
  ; h_sync = 2
  ; h_back = 1
  ; h_sync_positive = false
  ; v_visible = 4
  ; v_front = 1
  ; v_sync = 1
  ; v_back = 1
  ; v_sync_positive = false
  ; pixel_clock_hz = 1e6
  }
;;

let%expect_test "pixels written on one port, shown scaled from the other" =
  let address = Signal.input "address" 3 in
  let data = Signal.input "data" 2 in
  let enable = Signal.input "enable" 1 in
  let o =
    Ladder.Framebuffer.create
      (module De10_lite.Device)
      (pixel_clock small)
      ~write_clock:clock
      ~width:4
      ~height:2
      ~bpp:2
      ~palette:(Array.map [| 0x000000; 0x550000; 0xaa0000; 0xff0000 |] ~f:Ladder.of_rgb24)
      ~write:{ address; data; enable }
    |> ok_exn
  in
  let circuit =
    Circuit.create_exn
      ~name:"framebuffer"
      (Ladder.O.to_list (Ladder.O.map2 Ladder.O.port_names o ~f:Signal.output))
  in
  let sim = Cyclesim.create circuit in
  let pins = Ladder.O.map Ladder.O.port_names ~f:(Cyclesim.out_port sim) in
  let monitor = Ladder.Sim.monitor small in
  let cycle () =
    Ladder.Sim.model monitor pins;
    Cyclesim.cycle sim
  in
  Cyclesim.in_port sim "clear" := Bits.vdd;
  cycle ();
  Cyclesim.in_port sim "clear" := Bits.gnd;
  (* The top row counts 0 to 3 from the left, and the bottom row counts back down. *)
  for n = 0 to 7 do
    Cyclesim.in_port sim "address" := Bits.of_int ~width:3 n;
    Cyclesim.in_port sim "data" := Bits.of_int ~width:2 (if n < 4 then n else 7 - n);
    Cyclesim.in_port sim "enable" := Bits.vdd;
    cycle ()
  done;
  Cyclesim.in_port sim "enable" := Bits.gnd;
  while Ladder.Sim.num_frames monitor < 2 do
    cycle ()
  done;
  (* The second frame, the first drawn after the writes. Each pixel is its red
     level's top hex digit. *)
  let ppm = Ladder.Sim.ppm monitor 1 in
  let body = String.drop_prefix ppm (String.length "P6\n8 4\n255\n") in
  for y = 0 to 3 do
    print_endline
      (String.init 8 ~f:(fun x ->
         (Printf.sprintf "%x" (Char.to_int body.[3 * ((y * 8) + x)] lsr 4)).[0]))
  done;
  [%expect
    {|
    0055aaff
    0055aaff
    ffaa5500
    ffaa5500
    |}]
;;

let%expect_test "one frame tick per frame, at the start of vertical blanking" =
  let { Ladder.Framebuffer.Status.video = _; frame_tick; in_vertical_blank } =
    Ladder.Framebuffer.create_with_status
      (module De10_lite.Device)
      (pixel_clock small)
      ~write_clock:clock
      ~width:4
      ~height:2
      ~bpp:2
      ~palette:(Array.init 4 ~f:(fun _ -> Ladder.of_rgb24 0))
      ~write:(no_writes ~width:4 ~height:2 ~bpp:2)
    |> ok_exn
  in
  let circuit =
    Circuit.create_exn
      ~name:"framebuffer_status"
      [ Signal.output "frame_tick" frame_tick
      ; Signal.output "in_vertical_blank" in_vertical_blank
      ]
  in
  let sim = Cyclesim.create circuit in
  let tick = Cyclesim.out_port sim "frame_tick" in
  let blank = Cyclesim.out_port sim "in_vertical_blank" in
  Cyclesim.in_port sim "clear" := Bits.vdd;
  Cyclesim.cycle sim;
  Cyclesim.in_port sim "clear" := Bits.gnd;
  let ticks = ref [] in
  let blank_cycles = ref 0 in
  for cycle = 0 to (3 * Timing.h_total small * Timing.v_total small) - 1 do
    Cyclesim.cycle sim;
    if Bits.to_bool !tick then ticks := cycle :: !ticks;
    if Bits.to_bool !blank then Int.incr blank_cycles
  done;
  let ticks = List.rev !ticks in
  print_s
    [%message
      (ticks : int list)
        ~frame:(Timing.h_total small * Timing.v_total small : int)
        ~blank_cycles_per_frame:(!blank_cycles / 3 : int)];
  [%expect {| ((ticks (2 65 149 233)) (frame 84) (blank_cycles_per_frame 35)) |}]
;;

let%expect_test "a border composed over a framebuffer, lined up with it" =
  let address = Signal.input "address" 3 in
  let data = Signal.input "data" 2 in
  let enable = Signal.input "enable" 1 in
  let pixel_clock = pixel_clock small in
  let picture =
    Ladder.Framebuffer.layer
      (module De10_lite.Device)
      pixel_clock
      ~write_clock:clock
      ~width:4
      ~height:2
      ~bpp:2
      ~palette:(Array.map [| 0x000000; 0x550000; 0xaa0000; 0xff0000 |] ~f:Ladder.of_rgb24)
      ~write:{ address; data; enable }
    |> ok_exn
  in
  (* A latency-0 layer: the left column and the top row, in red level 0xf. *)
  let border =
    { Quartzite_drivers.Vga.Layer.latency = 0
    ; pixel =
        (fun ~x ~y ->
          { colour = Ladder.of_rgb24 0xff0000; opaque = Signal.(x ==:. 0 |: (y ==:. 0)) })
    }
  in
  let o = Ladder.of_layer pixel_clock (Ladder.compose pixel_clock [ border; picture ]) in
  let circuit =
    Circuit.create_exn
      ~name:"composed"
      (Ladder.O.to_list (Ladder.O.map2 Ladder.O.port_names o ~f:Signal.output))
  in
  let sim = Cyclesim.create circuit in
  let pins = Ladder.O.map Ladder.O.port_names ~f:(Cyclesim.out_port sim) in
  let monitor = Ladder.Sim.monitor small in
  let cycle () =
    Ladder.Sim.model monitor pins;
    Cyclesim.cycle sim
  in
  Cyclesim.in_port sim "clear" := Bits.vdd;
  cycle ();
  Cyclesim.in_port sim "clear" := Bits.gnd;
  (* Every framebuffer pixel at red level 0x5. *)
  for n = 0 to 7 do
    Cyclesim.in_port sim "address" := Bits.of_int ~width:3 n;
    Cyclesim.in_port sim "data" := Bits.of_int ~width:2 1;
    Cyclesim.in_port sim "enable" := Bits.vdd;
    cycle ()
  done;
  Cyclesim.in_port sim "enable" := Bits.gnd;
  while Ladder.Sim.num_frames monitor < 2 do
    cycle ()
  done;
  let ppm = Ladder.Sim.ppm monitor 1 in
  let body = String.drop_prefix ppm (String.length "P6\n8 4\n255\n") in
  for y = 0 to 3 do
    print_endline
      (String.init 8 ~f:(fun x ->
         (Printf.sprintf "%x" (Char.to_int body.[3 * ((y * 8) + x)] lsr 4)).[0]))
  done;
  [%expect
    {|
    ffffffff
    f5555555
    f5555555
    f5555555
    |}]
;;

let%expect_test "a layer's pixel applied twice, and an empty composition" =
  let layer =
    Ladder.Framebuffer.layer
      (module De10_lite.Device)
      (pixel_clock small)
      ~write_clock:clock
      ~width:4
      ~height:2
      ~bpp:2
      ~palette:(Array.init 4 ~f:(fun _ -> Ladder.of_rgb24 0))
      ~write:(no_writes ~width:4 ~height:2 ~bpp:2)
    |> ok_exn
  in
  let x = Signal.zero (Timing.x_bits small) in
  let y = Signal.zero (Timing.y_bits small) in
  ignore (layer.pixel ~x ~y : _ Quartzite_drivers.Vga.Layer.pixel);
  let show_raise f =
    match f () with
    | (_ : _) -> print_endline "did not raise"
    | exception exn -> print_s (Exn.sexp_of_t exn)
  in
  show_raise (fun () -> ignore (layer.pixel ~x ~y : _ Quartzite_drivers.Vga.Layer.pixel));
  show_raise (fun () ->
    ignore (Ladder.compose (pixel_clock small) [] : _ Quartzite_drivers.Vga.Layer.t));
  [%expect
    {|
    ("A VGA layer's [pixel] is applied once"
     (hint "pass each layer to [Vga.compose] or [Vga.of_layer] once"))
    "[Vga.compose] takes at least one layer"
    |}]
;;
