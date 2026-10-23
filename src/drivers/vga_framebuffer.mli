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

module type S = sig
  type rgb
  type video

  (** The VGA pins showing the framebuffer, written through [write] on [write_clock].
      [palette] has [2 ** bpp] colours, e.g., built with [of_rgb24]. [address] is
      [Signal.address_bits_for (width * height)] bits.

      Returns an error if the memory does not fit [device]'s block RAM, if [palette] has
      the wrong length, if [write]'s address is not [Signal.address_bits_for (width *
      height)] bits, its data not [bpp] bits or its enable not 1 bit, or if [width] and [height] do not scale to the visible area by a
      power of two. *)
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
