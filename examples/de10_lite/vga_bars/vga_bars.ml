(* Colour bars on the DE10-Lite's VGA connector at 640x480, 60 Hz. The other board's copy
   of this example differs only in the board it names.

   - The top three quarters are eight bars: white, yellow, cyan, green, magenta, red, blue
     and black
   - The bottom quarter is a grey ramp from black to white. The DE10-Lite's DAC has 4 bits
     per colour, so it shows 16 steps. The DE2-115's has 8 and shows 256
   - A white border one pixel wide runs round the edge of the visible area. A monitor that
     cuts off part of it, or shows black outside it, is showing the porches in the wrong
     place
   - LEDR0 is lit once the pixel clock's PLL has locked

   Every colour is written in 24 bits and narrowed to the board's DAC by [of_rgb24]. *)

open! Base
open Hardcaml
open Signal
open Quartzite
module Board = Design.Make (Quartzite_de10_lite.De10_lite)
module Vga = Quartzite_de10_lite.Peripherals.Vga
open Board

let timing = Quartzite_drivers.Vga.Timing.vga_640x480_60

let bars =
  [ 0xffffff; 0xffff00; 0x00ffff; 0x00ff00; 0xff00ff; 0xff0000; 0x0000ff; 0x000000 ]
;;

let picture ~x ~y =
  let width = timing.h_visible in
  let height = timing.v_visible in
  let bar_width = width / List.length bars in
  (* The last bar whose left edge [x] has passed. *)
  let bar =
    List.foldi bars ~init:(Vga.of_rgb24 0) ~f:(fun index colour_so_far colour ->
      Vga.Rgb.Of_signal.mux2
        (x >=:. index * bar_width)
        (Vga.of_rgb24 colour)
        colour_so_far)
  in
  (* x * 51 / 128 runs from 0 to 254 across 640 pixels. *)
  let grey = uresize (srl (x *: of_int ~width:6 51) 7) 8 in
  let ramp = Vga.of_rgb24_signal (concat_msb [ grey; grey; grey ]) in
  let border = x ==:. 0 |: (x ==:. width - 1) |: (y ==:. 0) |: (y ==:. height - 1) in
  Vga.Rgb.Of_signal.mux2
    border
    (Vga.of_rgb24 0xffffff)
    (Vga.Rgb.Of_signal.mux2 (y >=:. height * 3 / 4) ramp bar)
;;

let create scope (i : Signal.t I.t) =
  let pixel_clock =
    Quartzite_drivers.Vga.Pixel_clock.create
      (module Device.Pll)
      scope
      timing
      ~reference:(primary_domain i)
  in
  let locked = ~:((Quartzite_drivers.Vga.Pixel_clock.domain pixel_clock).clear) in
  let vga = Vga.create pixel_clock ~pixel:picture in
  { empty_output with leds = uresize locked num_leds }
  |> O.update_peripherals ~f:(fun p -> { p with vga })
;;
