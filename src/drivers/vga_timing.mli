open! Base
open Quartzite

(** The timing of a VGA video mode: the length of each part of a line in pixels, of each
    part of a frame in lines, and the pixel clock.

    A line is [h_visible] pixels of picture, then [h_front] pixels of front porch,
    [h_sync] pixels of sync pulse and [h_back] pixels of back porch. A frame is the same
    in lines.

    The three modes below are from the VESA Display Monitor Timing standard. *)

type t =
  { h_visible : int
  ; h_front : int
  ; h_sync : int
  ; h_back : int
  ; h_sync_positive : bool
    (** True if the horizontal sync pulse is high and the line idles low. *)
  ; v_visible : int
  ; v_front : int
  ; v_sync : int
  ; v_back : int
  ; v_sync_positive : bool
  ; pixel_clock_hz : float
  }
[@@deriving sexp_of, equal]

(** 640x480 at 59.94 Hz, from a 25.175 MHz pixel clock. Both syncs are negative. *)
val vga_640x480_60 : t

(** 800x600 at 60.32 Hz, from a 40 MHz pixel clock. Both syncs are positive. *)
val vga_800x600_60 : t

(** 1024x768 at 60.00 Hz, from a 65 MHz pixel clock. Both syncs are negative. *)
val vga_1024x768_60 : t

(** Pixels per line, including blanking. *)
val h_total : t -> int

(** Lines per frame, including blanking. *)
val v_total : t -> int

(** The width of the raster's [x]: enough bits for [h_total - 1]. *)
val x_bits : t -> int

(** The width of the raster's [y]: enough bits for [v_total - 1]. *)
val y_bits : t -> int

(** Frames per second. *)
val refresh_hz : t -> float

(** The tolerance a monitor allows on the pixel clock: 0.5% in the VESA standard. A PLL
    output within it shows the same picture as the exact frequency. *)
val pixel_clock_tolerance_ppm : int

(** The PLL config that makes this mode's pixel clock from [input], with
    [pixel_clock_tolerance_ppm] as the tolerance. Taking the device's PLL module keeps
    this independent of the device. E.g., with a design's [Device.Pll]:

    {[
      Vga_timing.pll_config (module Device.Pll) ~input:primary_clock vga_640x480_60
    ]} *)
val pll_config
  :  (module Pll_intf.S with type Config.t = 'config)
  -> input:Clock.t
  -> t
  -> 'config Or_error.t
