(* pixel_clock.ml *)

(* The board has a 50 MHz oscillator. This derives the 25.175 MHz VGA pixel clock from it
   with the device's PLL, and blinks one LED on each of the two clock domains:

   - LEDR0 toggles once a second, clocked by the board's 50 MHz oscillator
   - LEDR1 toggles once a second, clocked by the PLL's output
   - LEDR9 is the PLL's [locked] output
   - HEX5:HEX4, HEX3 and HEX1:HEX0 show the counters the library solved for, in hex

   The two blinkers are built the same way and given the frequency of the clock they run
   on, so on a working board they stay in step. That is the visible test of whether the
   derived clock is the requested frequency.

   Nothing here generates IP or opens the Quartus GUI. [Pll.create] instantiates the
   megafunction with the parameters [Config] solved for. *)

open! Base
open Hardcaml
open Signal
open Quartzite
module Board = Design.Make (Quartzite_de10_lite.De10_lite)
open Board

(* The PLL belongs to the device, and the board names its device, so a design reaches it
   without naming a chip. *)
module Pll = Device.Pll

let pixel_clock_hz = 25_175_000

(* Solved once, at elaboration. A PLL reaches a ratio of integers rather than an arbitrary
   frequency, and 25.175 MHz is not one of them off a 50 MHz reference, so [create] is the
   place that says how close it got. [ok_exn] is right here because the frequency is
   written above rather than coming from a user: an unreachable one is a mistake in this
   file, not a condition to handle. *)
let config =
  Pll.Config.create
    ~input:primary_clock
    ~outputs:[ Pll.Output.create ~frequency_hz:pixel_clock_hz () ]
    ()
  |> Or_error.ok_exn
;;

(* What the PLL output actually runs at, as a [Clock.t]. Anything on the derived domain
   that is timed in wall-clock units has to be given this rather than [primary_clock]. *)
let pixel_clock_spec = List.hd_exn (Pll.Config.output_clocks config)

let blinker ~domain ~hz =
  let tick = Utilities.With_domain.strobe_hz ~domain ~hz in
  reg_fb (Domain.reg_spec domain) ~enable:tick ~width:1 ~f:( ~: )
;;

(* [hz] is a parameter so a test can build the design with a blink rate it can simulate
   the same reason the board tour example takes its clock as a parameter. *)
let create ?(hz = 1.0) scope (i : Signal.t I.t) =
  let pll =
    Pll.create ~instance:"pixel_pll" scope config ~clock:i.clock ~areset:i.clear
  in
  (* One domain per PLL output: the output clock, the frequency it actually reaches, and
     its clear. The board's power-on reset is a counter on the board's oscillator, and a
     counter on a clock that is not running until the PLL locks never counts, so the
     derived domain's clear comes from [locked] instead: asserted asynchronously,
     released synchronously. *)
  let pixel_domain = List.hd_exn pll.domains in
  let system = blinker ~domain:(primary_domain i) ~hz in
  let pixel = blinker ~domain:pixel_domain ~hz in
  let byte value = of_int ~width:8 value in
  { empty_output with
    leds = concat_msb [ pll.locked; zero (num_leds - 3); pixel; system ]
  ; seven_segment =
      Displays.of_alist
        (module Signal)
        ~count:num_seven_segment
        [ ( 0
          , Seven_segment.display_hex
              ~digits:2
              (byte (Pll.Config.post_scale_counters config |> List.hd_exn)) )
        ; 3, Seven_segment.display_hex ~digits:1 (byte (Pll.Config.divide_by config))
        ; 4, Seven_segment.display_hex ~digits:2 (byte (Pll.Config.multiply_by config))
        ]
  }
;;
