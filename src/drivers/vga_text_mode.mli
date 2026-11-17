open! Base
open Hardcaml
open Quartzite

(** Text on a VGA connector: a grid of 8x16 character cells drawn from a character buffer
    in block RAM and the font in [Font_8x16].

    A 640x480 mode is 80 columns by 30 rows. The design writes a character into the buffer
    on its own clock and the picture reads the buffer on the pixel clock. The buffer is a
    dual-port memory with one port on each clock.

    A board applies [Make] in [Vga.Make], as [Peripherals.Vga.Text_mode]. [Console] turns a
    stream of bytes, such as [Jtag_uart]'s, into writes and scrolling.

    {2 Scrolling}

    The buffer holds [buffer_rows] rows, a power of two above [rows], and [scroll] picks
    the buffer row shown at the top. Scrolling down one line is adding 1 to [scroll]. The
    buffer row that comes into view at the bottom holds what was there [buffer_rows] lines
    ago, so the writer clears it first. [Console] does.

    [scroll] crosses to the pixel clock as a Gray code, so each bit can pass through its own
    synchronizer. This works only while [scroll] changes by at most 1 at a time and then
    holds for a few pixel clock cycles. *)

(** The number of columns of [timing]'s visible area: [h_visible / 8]. *)
val columns : Vga_timing.t -> int

(** The number of rows: [v_visible / 16]. *)
val rows : Vga_timing.t -> int

(** The rows the buffer holds: the smallest power of two above [rows timing]. 32 for
    640x480. *)
val buffer_rows : Vga_timing.t -> int

(** One write into the character buffer. [row] is a buffer row, from 0 to
    [buffer_rows - 1]. [column] is 7 bits and [character] 8 bits. A character code
    of 128 or above shows as blank. *)
module Write : sig
  type 'a t =
    { row : 'a
    ; column : 'a
    ; character : 'a
    ; enable : 'a
    }
  [@@deriving sexp_of]

  include Interface.S with type 'a t := 'a t
end

(** The result of [Make], given the board's VGA output type [video]. *)
module type S = sig
  type rgb
  type video

  (** The VGA pins showing the character buffer written through [write] on
      [write_clock]. Characters are [foreground] on [background], both 24-bit colours,
      white on black by default.

      [device] is a design's [Device]: the buffer and the font each take block RAM, and
      the [scroll] synchronizer takes the device's attributes. The font is a ROM, which on
      MAX 10 needs a configuration mode with memory initialisation ([Memory.rom]
      contributes this config). [scroll] is [Int.ceil_log2 (buffer_rows timing)] bits wide.

      Raises unless the visible area is a whole number of cells, and at most 128 columns
      wide. *)
  val create
    :  ?foreground:int
    -> ?background:int
    -> (module Device_intf.S)
    -> Scope.t
    -> Vga_pixel_clock.t
    -> write_clock:Signal.t
    -> write:Signal.t Write.t
    -> scroll:Signal.t
    -> video

  (** The text as a layer for [Vga.compose] or [Vga.of_layer]. [create] is [layer]
      followed by [Vga.of_layer]. Takes the same arguments as [create] and raises in the
      same cases.

      A pixel of a character's glyph is opaque and [foreground]. Every other pixel is
      [background] and not opaque, so over another layer the text is drawn without its
      background. The buffer, the font and the [scroll] synchronizer are built here.
      [latency] is 2. *)

  val layer
    :  ?foreground:int
    -> ?background:int
    -> (module Device_intf.S)
    -> Scope.t
    -> Vga_pixel_clock.t
    -> write_clock:Signal.t
    -> write:Signal.t Write.t
    -> scroll:Signal.t
    -> rgb Vga_layer.t
end

module Make (Video : sig
    module Rgb : Interface.S

    type video

    val create
      :  ?latency:int
      -> Vga_pixel_clock.t
      -> pixel:(x:Signal.t -> y:Signal.t -> Signal.t Rgb.t)
      -> video

    val of_rgb24 : int -> Signal.t Rgb.t
  end) : S with type rgb := Signal.t Video.Rgb.t and type video := Video.video

(** A text console: bytes in, characters on the screen, and scrolling once the cursor
    reaches the bottom.

    A printable byte (0x20 to 0x7E) is written at the cursor, which then moves right and
    to the next line past the last column. A carriage return or a line feed moves the
    cursor to the start of the next line. A line feed straight after a carriage return
    does nothing. nios2-terminal sends Enter as a carriage return alone. Backspace (0x08 or
    0x7F) moves the cursor left and clears that cell. Everything else is ignored.

    Each new line first clears the row it moves to, one cell per cycle. Bytes wait in a
    FIFO of [fifo_depth] so that a byte arriving every few cycles is not lost. *)
module Console : sig
  type t =
    { write : Signal.t Write.t (** To [create]'s [write]. *)
    ; scroll : Signal.t (** To [create]'s [scroll]. *)
    ; ready : Signal.t (** Low when the FIFO is full. *)
    }

  (** 64. *)
  val fifo_depth : int

  (** A console for [timing]'s screen, in [domain], whose clock is [create]'s
      [write_clock]. [byte] is valid for one cycle per byte, as [Jtag_uart.O.rx] is. *)
  val create : Domain.t -> Vga_timing.t -> byte:Signal.t With_valid.t -> t
end
