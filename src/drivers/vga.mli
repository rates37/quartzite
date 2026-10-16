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

    [create] adds an output delay on every colour and sync port against the pixel clock.
    From the DAC's own numbers. See [Resistor_ladder] and [Adv7123]. *)

module Timing = Vga_timing

(** The pixel clock of a video mode from the device's PLL. *)
module Pixel_clock : sig
  type t

  (** Instantiates [pll] (a design's [Device.Pll]) on [reference]'s clock to make
      [timing]'s pixel clock, within [Timing.pixel_clock_tolerance_ppm]. [instance] names
      the PLL instance and defaults to ["vga_pll"]. It is part of the clock's name in the
      .sdc, so using two pixel clocks in one design means they need different names.

      Contributes [Sdc.Derive_pll_clocks] (through [Pll.create]), and an
      [Sdc.Asynchronous_clock_groups] with [reference]'s clock in one group and the pixel
      clock in the other.

      Raises if the PLL cannot reach the pixel clock from [reference]. *)
  val create
    :  (module Pll_intf.S)
    -> ?instance:string
    -> Scope.t
    -> Timing.t
    -> reference:Domain.t
    -> t

  (** The pixel clock with no PLL, for a test that simulates the raster on its own
      clock. It has no clock name. *)
  val of_domain : Domain.t -> Timing.t -> t

  (** The pixel clock's domain. Its clear is held until the PLL locks. *)
  val domain : t -> Domain.t

  val timing : t -> Timing.t

  (** The name [derive_pll_clocks] gives the PLL output, as a pattern that matches it at
      any depth of the hierarchy. [None] from [of_domain]. *)
  val sdc_clock : t -> string option

  (** The PLL output pin, as a pattern for [get_pins]. [None] from [of_domain]. *)
  val sdc_pll_output : t -> string option
end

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
end

(** Resistors from each colour pin to the connector, as on the DE10-Lite. No pins
    besides colour and sync.

    A resistor ladder has no clock and a monitor samples the analog level at a phase of
    its own.No setup and hold numbers exist to constrain against. What does matter is
    the skew between the pins. Consider a colour bit that reaches the connector late. It
    will show as a fringe of the wrong colour at an edge. The constraint asks every colour
    and sync pin to settle within half a pixel of the pixel clock edge that launched it. *)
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
  (** A colour as the DAC input expects. *)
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

  (** One group, named ["vga"] holding [Config.pins]. *)
  val pin_groups : (string * Pin.t list) list

  (** Empty. The constraints need the pixel clock's name so [create] contributes them. *)
  val sdc_constraints : Sdc.t list

  (** Empty. *)
  val tristate_ports : Tristate_wrapper.Port.t list

  (** Every pin low: black, and both syncs held at 0. A design's [empty_output] is the
      same value. *)
  val off : Signal.t O.t

  (** The VGA pins for a picture whose colour at each pixel is [pixel ~x ~y], with [x] and
      [y] as in [Raster]. [pixel] is combinational: its result is shown at the position it
      was given.

      Every pin passes through one register on the pixel clock, so the pins change
      together one cycle after the raster. Outside the visible area the colour is black
      whatever [pixel] returns, since a monitor measures the black level during blanking.

      Contributes the [Dac]'s timing constraints, unless [pixel_clock] is from
      [Pixel_clock.of_domain]. Raises if [pixel] returns a colour of the wrong widths. *)
  val create
    :  Pixel_clock.t
    -> pixel:(x:Signal.t -> y:Signal.t -> Signal.t Rgb.t)
    -> Signal.t O.t

  (** A 24-bit colour, 0xRRGGBB, as the DAC takes it. A channel narrower than 8 bits keeps
      the top bits of the colour. A design can write its colours in 24 bits andshow them
      at full depth where the DAC has 8 bits per channel and at the nearest level where it
      has fewer. *)
  val of_rgb24 : int -> Signal.t Rgb.t

  (** [of_rgb24] for a colour computed in the design: a 24-bit signal, red in the top
      byte. Raises unless [colour] is 24 bits wide. *)
  val of_rgb24_signal : Signal.t -> Signal.t Rgb.t

  (** A monitor on the VGA pins for [Board_sim]. *)
  module Sim : sig
    type t

    (** A monitor for [timing]. It finds each frame from the sync pulses, as a real
        monitor does, so a design whose sync timing is wrong shows the picture in the
        wrong place, or no complete frame at all. *)
    val monitor : Timing.t -> t

    (** The per-cycle function to pass to [Board_sim.Make(B).attach], given the VGA
        ports out of the board's peripheral records:

        {[
          Sim.attach sim (fun o _ -> Vga.Sim.model monitor o.vga)
        ]}

        It samples the pins once per cycle so the design's pixel clock is taken to be
        the simulation's clock. *)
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
