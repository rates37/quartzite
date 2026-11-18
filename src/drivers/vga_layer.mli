open! Base
open Hardcaml

(** A picture as a pixel source for drawing several pictures on one VGA connector.

    A board's [Vga.compose] stacks layers and [Vga.of_layer] turns one into pins. [rgb] is
    the board's colour, [Signal.t Vga.Rgb.t]. *)

(** One pixel of a layer. Where [opaque] is low the layers below show through.
    [Vga.of_layer] shows [colour] whatever [opaque] is. *)
type 'rgb pixel =
  { colour : 'rgb
  ; opaque : Signal.t
  }

(** [pixel ~x ~y] is the layer's pixel at the raster position [x], [y], valid [latency]
    pixel clock cycles later. [x] and [y] are [Vga_timing.x_bits] and [Vga_timing.y_bits]
    wide.

    A layer from [Text_mode.layer] or [Framebuffer.layer] builds its memories when it is
    created, so its contributions to the build are made whether or not [pixel] is
    applied. Its [pixel] connects the raster to that logic and raises if applied a second
    time. Apply it once, or through [Vga.compose] or [Vga.of_layer]. A layer never
    applied is connected to no output, and is left out of the circuit. *)
type 'rgb t =
  { pixel : x:Signal.t -> y:Signal.t -> 'rgb pixel
  ; latency : int
  }

(** A layer whose logic is built now, from wires standing for [x] and [y]. [f] receives
    those wires and returns the pixel. The returned layer's [pixel] drives the wires from
    its arguments and raises if applied twice. *)
val build
  :  Vga_timing.t
  -> latency:int
  -> f:(x:Signal.t -> y:Signal.t -> 'rgb pixel)
  -> 'rgb t
