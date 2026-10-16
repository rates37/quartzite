open! Base
open Hardcaml
open Quartzite

(** The pixel clock of a VGA video mode from the device's PLL. *)

type t

(** Instantiates [pll] (a design's [Device.Pll]) on [reference]'s clock to make
    [timing]'s pixel clock within [Vga_timing.pixel_clock_tolerance_ppm]. [instance] names
    the PLL instance and defaults to ["vga_pll"]. It is part of the clock's name in the
    .sdc, so using two pixel clocks in one design means they need different names.

    Contributes [Sdc.Derive_pll_clocks] (through [Pll.create]) and an
    [Sdc.Asynchronous_clock_groups] with [reference]'s clock in one group and the pixel
    clock in the other.

    Raises if the PLL cannot reach the pixel clock from [reference]. *)
val create
  :  (module Pll_intf.S)
  -> ?instance:string
  -> Scope.t
  -> Vga_timing.t
  -> reference:Domain.t
  -> t

(** The pixel clock with no PLL. For a test that simulates the raster on its own
    clock. It has no clock name. *)
val of_domain : Domain.t -> Vga_timing.t -> t

(** The pixel clock's domain. Its clear is held until the PLL locks. *)
val domain : t -> Domain.t

val timing : t -> Vga_timing.t

(** The name [derive_pll_clocks] gives the PLL output as a pattern that matches it at
    any depth of the hierarchy. [None] from [of_domain]. *)
val sdc_clock : t -> string option

(** The PLL output pin as a pattern for [get_pins]. [None] from [of_domain]. *)
val sdc_pll_output : t -> string option
