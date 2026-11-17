open! Base
open Hardcaml
open Quartzite

(** A picture held in block RAM: [width] by [height] pixels of [bpp] bits each, every
    value an index into a palette.

    The design writes a pixel on its own clock and the picture reads the memory on the
    pixel clock. The memory is dual-port with one port on each clock.

    A framebuffer smaller than the visible area is scaled up by a power of two in each
    direction: 320x240 on a 640x480 mode shows each pixel as a 2x2 square.

    {2 Memory}

    The memory is [width * height * bpp] bits, and it must fit the device's block RAM.
    [create] checks with [Memory.check_fits] and returns the error, naming the part.
    A 640x480 framebuffer at 8 bits per pixel is 2,457,600 bits: it fits the DE2-115's
    Cyclone IV E but not the DE10-Lite's MAX 10. *)

(** One write into the framebuffer. [address] is [y * width + x]. [data] is [bpp] bits. *)
module Write : sig
  type 'a t =
    { address : 'a
    ; data : 'a
    ; enable : 'a
    }
  [@@deriving sexp_of]
end

(** The bits a framebuffer of this size holds. *)
val bits : width:int -> height:int -> bpp:int -> int

(** The pins from [create_with_status] or the layer from [layer_with_status], with the
    raster's vertical blanking taken into the writer's clock domain. *)
module Status : sig
  type 'a t =
    { video : 'a (** The VGA pins, or the layer. *)
    ; frame_tick : Signal.t
      (** High for one [write_clock] cycle per displayed frame at the start of vertical
        blanking. *)
    ; in_vertical_blank : Signal.t
      (** High on [write_clock] while the raster is below the visible lines. A write in
        this window changes the picture between two frames so it doesn't tear. *)
    }
end

module type S = sig
  type rgb
  type video

  module Status = Status

  (** The VGA pins showing the framebuffer, written through [write] on [write_clock].
      [palette] has [2 ** bpp] colours, e.g., built with [of_rgb24]. [address] is
      [Signal.address_bits_for (width * height)] bits.

      Returns an error if the memory does not fit [device]'s block RAM, if [palette] has
      the wrong length, if [write]'s address is not [Signal.address_bits_for (width *
      height)] bits, its data not [bpp] bits or its enable not 1 bit, or if [width] and
      [height] do not scale to the visible area by a power of two. *)
  val create
    :  (module Device_intf.S)
    -> Vga_pixel_clock.t
    -> write_clock:Signal.t
    -> width:int
    -> height:int
    -> bpp:int
    -> palette:rgb array
    -> write:Signal.t Write.t
    -> video Or_error.t

  (** [create], with the frame tick and the vertical blanking on [write_clock].

      Both come from the raster's line count on the pixel clock, registered, then passed
      through [Utilities.synchronizer] into [write_clock]'s domain. They follow the raster
      by the synchroniser's two [write_clock] cycles plus up to one more. [frame_tick] is
      the rising edge of [in_vertical_blank]. They name no sync polarity.

      The raster waits in the vertical sync pulse while the pixel clock's domain is in
      reset, so [in_vertical_blank] is high then and [frame_tick] fires once as the
      design comes out of configuration.

      In [Board_sim] the simulation's clock is both the pixel clock and [write_clock], so
      [frame_tick] fires once every [h_total * v_total] cycles. On hardware it fires once
      every [h_total * v_total] pixel clock cycles, which is a different number of
      [write_clock] cycles whenever the two clocks differ. *)
  val create_with_status
    :  (module Device_intf.S)
    -> Vga_pixel_clock.t
    -> write_clock:Signal.t
    -> width:int
    -> height:int
    -> bpp:int
    -> palette:rgb array
    -> write:Signal.t Write.t
    -> video Status.t Or_error.t

  (** The framebuffer as a layer, for [Vga.compose] or [Vga.of_layer]. [create] is
      [layer] followed by [Vga.of_layer]. Takes the same arguments as [create] and returns
      the same errors.

      The memory is built here so its block RAM and the read-during-write warning
      (276027) on its two clocks are part of the design, regardless of how the layer is used.
      Every pixel is opaque. [latency] is 2. *)
  val layer
    :  (module Device_intf.S)
    -> Vga_pixel_clock.t
    -> write_clock:Signal.t
    -> width:int
    -> height:int
    -> bpp:int
    -> palette:rgb array
    -> write:Signal.t Write.t
    -> rgb Vga_layer.t Or_error.t

  (** [layer], with the frame tick and the vertical blanking of [create_with_status]. Both
      follow the raster only once the layer's [pixel] is applied. *)
  val layer_with_status
    :  (module Device_intf.S)
    -> Vga_pixel_clock.t
    -> write_clock:Signal.t
    -> width:int
    -> height:int
    -> bpp:int
    -> palette:rgb array
    -> write:Signal.t Write.t
    -> rgb Vga_layer.t Status.t Or_error.t
end

module Make (Video : sig
    module Rgb : Interface.S

    type video

    val create
      :  ?latency:int
      -> Vga_pixel_clock.t
      -> pixel:(x:Signal.t -> y:Signal.t -> Signal.t Rgb.t)
      -> video
  end) : S with type rgb := Signal.t Video.Rgb.t and type video := Video.video
