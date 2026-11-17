open! Base
open Hardcaml

type 'rgb pixel =
  { colour : 'rgb
  ; opaque : Signal.t
  }

type 'rgb t =
  { pixel : x:Signal.t -> y:Signal.t -> 'rgb pixel
  ; latency : int
  }

let build timing ~latency ~f =
  let x = Signal.wire (Vga_timing.x_bits timing) in
  let y = Signal.wire (Vga_timing.y_bits timing) in
  let result = f ~x ~y in
  let applied = ref false in
  let pixel ~x:raster_x ~y:raster_y =
    if !applied
    then
      raise_s
        [%message
          "A VGA layer's [pixel] is applied once"
            ~hint:"pass each layer to [Vga.compose] or [Vga.of_layer] once"];
    applied := true;
    Signal.(x <== raster_x);
    Signal.(y <== raster_y);
    result
  in
  { pixel; latency }
;;
