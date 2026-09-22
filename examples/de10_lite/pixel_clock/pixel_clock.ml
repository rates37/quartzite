open! Base
open Hardcaml
open Signal
open Quartzite
module Board = Design.Make (Quartzite_de10_lite.De10_lite)
open Board
module Pll = Device.Pll

let pixel_clock_hz = 25_175_000

let config =
  Pll.Config.create
    ~input:primary_clock
    ~outputs:[ Pll.Output.create ~frequency_hz:pixel_clock_hz () ]
    ()
  |> Or_error.ok_exn
;;

let pixel_clock_spec = List.hd_exn (Pll.Config.output_clocks config)

let blinker ~domain ~hz =
  let tick = Utilities.With_domain.strobe_hz ~domain ~hz in
  reg_fb (Domain.reg_spec domain) ~enable:tick ~width:1 ~f:( ~: )
;;

let create ?(hz = 1.0) scope (i : Signal.t I.t) =
  let pll =
    Pll.create ~instance:"pixel_pll" scope config ~clock:i.clock ~areset:i.clear
  in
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
