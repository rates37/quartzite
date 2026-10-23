open! Core
open Quartzite
module Timing = Quartzite_drivers.Vga_timing

let modes =
  [ "640x480", Timing.vga_640x480_60
  ; "800x600", Timing.vga_800x600_60
  ; "1024x768", Timing.vga_1024x768_60
  ]
;;

let%expect_test "totals and refresh rates" =
  List.iter modes ~f:(fun (name, timing) ->
    printf
      "%-8s h_total=%d v_total=%d refresh=%.2f Hz\n"
      name
      (Timing.h_total timing)
      (Timing.v_total timing)
      (Timing.refresh_hz timing));
  [%expect
    {|
    640x480  h_total=800 v_total=525 refresh=59.94 Hz
    800x600  h_total=1056 v_total=628 refresh=60.32 Hz
    1024x768 h_total=1344 v_total=806 refresh=60.00 Hz
    |}]
;;

let show_pll_configs
      (type config)
      name
      (module Pll : Pll_intf.S with type Config.t = config)
  =
  List.iter modes ~f:(fun (mode, timing) ->
    let config =
      Timing.pll_config
        (module Pll)
        ~input:Quartzite_de10_lite.De10_lite.primary_clock
        timing
      |> ok_exn
    in
    printf
      "%-10s %-8s %.4f MHz  %+.0f ppm\n"
      name
      mode
      (List.hd_exn (Pll.Config.actual_frequencies_hz config) /. 1e6)
      (List.hd_exn (Pll.Config.error_ppm config)))
;;

let%expect_test "the pixel clock from 50 MHz, on both families" =
  show_pll_configs "MAX 10" (module Quartzite_max10.Pll);
  show_pll_configs "Cyclone IV" (module Quartzite_cyclone4.Pll);
  [%expect
    {|
    MAX 10     640x480  25.1736 MHz  -55 ppm
    MAX 10     800x600  40.0000 MHz  +0 ppm
    MAX 10     1024x768 65.0000 MHz  +0 ppm
    Cyclone IV 640x480  25.1736 MHz  -55 ppm
    Cyclone IV 800x600  40.0000 MHz  +0 ppm
    Cyclone IV 1024x768 65.0000 MHz  +0 ppm
    |}]
;;
