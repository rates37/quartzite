open! Base
open Quartzite

type t =
  { h_visible : int
  ; h_front : int
  ; h_sync : int
  ; h_back : int
  ; h_sync_positive : bool
  ; v_visible : int
  ; v_front : int
  ; v_sync : int
  ; v_back : int
  ; v_sync_positive : bool
  ; pixel_clock_hz : float
  }
[@@deriving sexp_of, equal]

let vga_640x480_60 =
  { h_visible = 640
  ; h_front = 16
  ; h_sync = 96
  ; h_back = 48
  ; h_sync_positive = false
  ; v_visible = 480
  ; v_front = 10
  ; v_sync = 2
  ; v_back = 33
  ; v_sync_positive = false
  ; pixel_clock_hz = 25.175e6
  }
;;

let vga_800x600_60 =
  { h_visible = 800
  ; h_front = 40
  ; h_sync = 128
  ; h_back = 88
  ; h_sync_positive = true
  ; v_visible = 600
  ; v_front = 1
  ; v_sync = 4
  ; v_back = 23
  ; v_sync_positive = true
  ; pixel_clock_hz = 40e6
  }
;;

let vga_1024x768_60 =
  { h_visible = 1024
  ; h_front = 24
  ; h_sync = 136
  ; h_back = 160
  ; h_sync_positive = false
  ; v_visible = 768
  ; v_front = 3
  ; v_sync = 6
  ; v_back = 29
  ; v_sync_positive = false
  ; pixel_clock_hz = 65e6
  }
;;

let h_total t = t.h_visible + t.h_front + t.h_sync + t.h_back
let v_total t = t.v_visible + t.v_front + t.v_sync + t.v_back
let x_bits t = Int.ceil_log2 (h_total t)
let y_bits t = Int.ceil_log2 (v_total t)
let refresh_hz t = t.pixel_clock_hz /. Int.to_float (h_total t * v_total t)
let pixel_clock_tolerance_ppm = 5000

let pll_config
      (type config)
      (module Pll : Pll_intf.S with type Config.t = config)
      ~input
      t
  =
  Pll.Config.create
    ~tolerance_ppm:pixel_clock_tolerance_ppm
    ~input
    ~outputs:
      [ Pll.Output.create ~frequency_hz:(Float.iround_nearest_exn t.pixel_clock_hz) () ]
    ()
;;
