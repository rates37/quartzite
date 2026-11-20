open! Base
open Hardcaml
open Quartzite

(** The VGA connector: a pixel clock, a raster counted on it, colour through a DAC, and
    the two sync pulses.

    A design asks for a video mode's pixel clock, then describes the picture as the colour
    of each pixel:

    {[
      let pixel_clock =
        Vga.Pixel_clock.create
          (module Device.Pll)
          scope
          Vga.Timing.vga_640x480_60
          ~reference:(primary_domain i)
      in
      let vga =
        Peripherals.Vga.create pixel_clock ~pixel:(fun ~x ~y ->
          Peripherals.Vga.of_rgb24 0xff0000)
      in
      empty_output |> O.update_peripherals ~f:(fun p -> { p with vga })
    ]}

    The timing, the sync pulses, the blanking, and the simulation model are the same on
    every board. A board applies [Make] with the width of each colour channel and its DAC.

    {2 Timing constraints}

    [Pixel_clock.create] puts the pixel clock and the clock it comes from in separate
    asynchronous groups, so a path between them is not analysed as if the two were
    related. Cross between them through a synchronizer or a dual-port memory.

    [create] adds an output delay on every colour and sync port against the pixel clock,
    from the DAC's own numbers. See [Resistor_ladder] and [Adv7123]. *)

module Timing = Vga_timing

(** The pixel clock of a video mode from the device's PLL. *)
module Pixel_clock = Vga_pixel_clock

(** A picture as a pixel source for [compose] and [of_layer]. *)
module Layer = Vga_layer

(** The position of the raster counted on the pixel clock.

    [x] counts the pixels of a line from 0 (the first visible pixel) to
    [Timing.h_total - 1]. [y] counts lines the same way and steps where [x] goes back to
    0. [active] is high while both are in the visible area. [hs] and [vs] are the levels
    of the sync pins, with the mode's polarity applied. Both pulses start together at the
    start of a horizontal sync pulse. [start_of_line] is high on pixel 0 of each line and
    [start_of_frame] on pixel 0 of line 0. *)
module Raster : sig
  type 'a t =
    { x : 'a
    ; y : 'a
    ; active : 'a
    ; hs : 'a
    ; vs : 'a
    ; start_of_frame : 'a
    ; start_of_line : 'a
    }
  [@@deriving sexp_of]

  include Interface.S with type 'a t := 'a t
end

(** The raster for [timing] on [clock]. [x] and [y] are wide enough for
    [Timing.h_total] and [Timing.v_total].

    While [clear] is high, the raster waits at the start of the vertical sync pulse, so the
    first frame after a reset begins with a sync pulse a monitor can lock to. *)
val raster : clock:Signal.t -> clear:Signal.t -> Timing.t -> Signal.t Raster.t

(** The part between the FPGA's colour pins and the connector. *)
module type Dac = sig
  (** The DAC's pins besides colour and sync. Each port is named as on the board, e.g.,
      [vga_clk]. *)
  module O : Interface.S

  (** The level of each pin in [O]. [active] is high while the colour pins carry a visible
      pixel and changes with them. *)
  val drive : pixel_clock:Signal.t -> active:Signal.t -> Signal.t O.t

  (** The timing constraints for the colour and sync ports ([video_ports], as [get_ports]
      patterns) and for [O]'s ports, against [pixel_clock]. *)
  val sdc_constraints : Pixel_clock.t -> video_ports:string list -> Sdc.t list

  (** The Quartus messages every design driving this DAC raises, each allowed with its
      reason. Combine it into the design's policy. Empty for a DAC that raises none. *)
  val message_policy : Message_policy.t
end

(** Resistors from each colour pin to the connector, as on the DE10-Lite. No pins
    besides colour and sync.

    A resistor ladder has no clock, and a monitor samples the analog level at a phase of
    its own, so no setup and hold numbers exist to constrain against. The skew between the
    pins still counts: a colour bit that reaches the connector late shows as a fringe of
    the wrong colour at an edge. The constraint requires every colour and sync pin to
    settle within half a pixel of the pixel clock edge that launched it. Its
    [message_policy] is empty. *)
module Resistor_ladder : Dac with module O = Interface.Empty

(** An Analog Devices ADV7123 triple 10-bit DAC (as on the DE2-115). It samples colour,
    sync and blanking on the rising edge of its own clock pin.

    [vga_clk] is the pixel clock inverted, so the DAC samples in the middle of each
    pixel. [vga_blank_n] is low outside the visible area, which drives the DAC's outputs
    to the blanking level. [vga_sync_n] is held low, which turns off sync on green.

    The constraints declare [vga_clk] as a clock generated from the PLL output with
    [-invert], and every pin the DAC samples has an output delay against it from the
    datasheet's setup time t1 of 0.2 ns and hold time t2 of 1.5 ns (ADV7123 datasheet
    rev. D, 3.3 V timing specifications, since the DE2-115 runs the DAC from 3.3 V). *)
module Adv7123 : sig
  module O : sig
    type 'a t =
      { clk : 'a
      ; blank_n : 'a
      ; sync_n : 'a
      }
    [@@deriving sexp_of]

    include Interface.S with type 'a t := 'a t
  end

  (** [message_policy] allows 15064, which every design driving the DAC raises: the PLL
      output reaches [vga_clk] through ordinary routing, so its jitter depends on the
      logic around it. At 25 MHz the DAC samples half a pixel after the data changes, and
      the timing report's margin includes that routing. *)
  include Dac with module O := O

  (** The name of the clock on [vga_clk] in the .sdc. *)
  val sdc_clock : string
end

module Make (Config : sig
    val red_bits : int
    val green_bits : int
    val blue_bits : int

    module Dac : Dac

    (** Every pin of the connector with ports named [vga_r], [vga_g], [vga_b], [vga_hs],
        [vga_vs] and the [Dac]'s ports. *)
    val pins : Pin.t list
  end) : sig
  (** A colour at the widths of the DAC's inputs. *)
  module Rgb : sig
    type 'a t =
      { r : 'a
      ; g : 'a
      ; b : 'a
      }
    [@@deriving sexp_of]

    include Interface.S with type 'a t := 'a t
  end

  (** [Config.Dac]'s pins. *)
  module Dac_pins : Interface.S with type 'a t = 'a Config.Dac.O.t

  module O : sig
    type 'a t =
      { r : 'a
      ; g : 'a
      ; b : 'a
      ; hs : 'a
      ; vs : 'a
      ; dac : 'a Dac_pins.t
      }
    [@@deriving sexp_of]

    include Interface.S with type 'a t := 'a t
  end

  (** One group, named ["vga"], holding [Config.pins]. *)
  val pin_groups : (string * Pin.t list) list

  (** Empty. The constraints need the pixel clock's name, so [create] contributes them. *)
  val sdc_constraints : Sdc.t list

  (** Empty. *)
  val tristate_ports : Tristate_wrapper.Port.t list

  (** Every pin low: black, and both syncs held at 0. A design's [empty_output] is the
      same value. *)
  val off : Signal.t O.t

  (** The VGA pins for a picture whose colour at each pixel is [pixel ~x ~y], with [x] and
      [y] as in [Raster]. [pixel]'s colour appears [latency] cycles after the position it
      was given. [latency] defaults to 0. A [pixel] that reads a memory, as [Text_mode] and
      [Framebuffer] do, passes the memory's read latency, and [create] delays the sync
      pulses and the blanking by the same number of cycles.

      Every pin passes through one register on the pixel clock, so the pins change
      together one cycle after the raster. Outside the visible area the colour is black
      whatever [pixel] returns, since a monitor measures the black level during blanking.

      Contributes the [Dac]'s timing constraints, unless [pixel_clock] is from
      [Pixel_clock.of_domain]. Raises if [pixel] returns a colour of the wrong widths. *)
  val create
    :  ?latency:int
    -> Pixel_clock.t
    -> pixel:(x:Signal.t -> y:Signal.t -> Signal.t Rgb.t)
    -> Signal.t O.t

  (** The VGA pins showing [layer]: [create] with the layer's [latency], showing each
      pixel's colour. Applies the layer's [pixel]. *)
  val of_layer : Pixel_clock.t -> Signal.t Rgb.t Layer.t -> Signal.t O.t

  (** One layer drawn from [layers], the first on top. At each pixel the colour is that of
      the first layer whose pixel is opaque there, or the last layer's if none is. The
      result is opaque where any layer is.

      [latency] is the largest of the layers'. A layer with a smaller latency is delayed by
      registers on the pixel clock after its [pixel], so its colour and opacity line up
      with the others. A layer computed from [x] and [y] alone, such as a border, is
      written with latency 0 and doesn't need a delay of its own.

      {[
        let text = Vga.Text_mode.layer (module Device) scope pixel_clock ... in
        let border =
          { Vga.Layer.latency = 0
          ; pixel =
              (fun ~x ~y ->
                { colour = Vga.of_rgb24 0xffffff
                ; opaque = x ==:. 0 |: (y ==:. 0)
                })
          }
        in
        Vga.of_layer pixel_clock (Vga.compose pixel_clock [ border; text ])
      ]}

      Applies each layer's [pixel] when the result's [pixel] is applied, so pass each
      layer to [compose] once. Raises if list is empty. *)
  val compose : Pixel_clock.t -> Signal.t Rgb.t Layer.t list -> Signal.t Rgb.t Layer.t

  (** A 24-bit colour, 0xRRGGBB, as the DAC takes it. A channel narrower than 8 bits keeps
      the top bits of the colour. A design can write its colours in 24 bits and show them
      at full depth where the DAC has 8 bits per channel and at the nearest level where it
      has fewer. *)
  val of_rgb24 : int -> Signal.t Rgb.t

  (** [of_rgb24] for a colour computed in the design: a 24-bit signal, red in the top
      byte. Raises unless [colour] is 24 bits wide. *)
  val of_rgb24_signal : Signal.t -> Signal.t Rgb.t

  (** Text from a character buffer. See [Vga_text_mode]. *)
  module Text_mode :
    Vga_text_mode.S with type rgb := Signal.t Rgb.t and type video := Signal.t O.t

  (** A picture from a framebuffer. See [Vga_framebuffer]. *)
  module Framebuffer :
    Vga_framebuffer.S with type rgb := Signal.t Rgb.t and type video := Signal.t O.t

  (** A monitor on the VGA pins for [Board_sim]. *)
  module Sim : sig
    type t

    (** A monitor for [timing]. It finds each frame from the sync pulses, as a real
        monitor does. It also measures each pulse: the cycles between horizontal pulses
        and in each one, and the lines between vertical pulses and in each one. [model]
        raises on the first measurement that differs from [timing], so a porch a pixel
        too long or a sync of the wrong polarity fails. A pulse already under way on the
        monitor's first sample is not measured. *)
    val monitor : Timing.t -> t

    (** The per-cycle function to pass to [Board_sim.Make(B).attach], given the VGA
        ports out of the board's peripheral records:

        {[
          Sim.attach sim (fun o _ -> Vga.Sim.model monitor o.vga)
        ]}

        It samples the pins once per cycle, so the simulation's clock stands in for the
        pixel clock. *)
    val model : t -> Bits.t ref O.t -> unit

    (** The number of complete frames seen so far. A frame is complete once every visible
        pixel of it has been sampled. *)
    val num_frames : t -> int

    (** Frame [n] (0 for the first) as a binary PPM (P6) image, each channel scaled to 8
        bits. *)
    val ppm : t -> int -> string

    (** Writes each complete frame into [dir] as [frame_0000.ppm], [frame_0001.ppm], ... *)
    val write_ppm : t -> dir:string -> unit
  end
end
