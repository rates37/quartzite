(* A spirit level on the DE10-Lite's accelerometer.

   - The LEDs light a bar from the centre towards the side the board tilts down, reaching
     the end at 1 g, which is the board on its edge
   - SW0 picks the axis: down for X, up for Y
   - HEX3:HEX0 show that axis's count in hex, 256 to the g, negative counts from FFFF down
   - HEX5:HEX4 count samples, 100 a second, so they climb while the chip runs *)

open! Base
open Hardcaml
open Signal
open Quartzite
module Board = Design.Make (Quartzite_de10_lite.De10_lite)
module Accelerometer = Quartzite_de10_lite.Peripherals.Accelerometer
open Board

(* The LED for [count]: -256 (-1 g) or below at LED 0, 255 or above at LED 9, and level
   at LED 5. *)
let position count =
  let clamped =
    mux2
      (count <+. -256)
      (of_int ~width:16 (-256))
      (mux2 (count >+. 255) (of_int ~width:16 255) count)
  in
  let offset = sel_bottom (clamped +:. 256) 9 in
  sel_bottom (drop_bottom (uresize offset 12 *: of_int ~width:3 5) 8) 4
;;

(* Every LED from the level one, 5, to [led], inclusive. *)
let bar led =
  concat_lsb
    (List.init num_leds ~f:(fun n ->
       let n = of_int ~width:4 n in
       mux2 (led >=:. 5) (n >=:. 5 &: (n <=: led)) (n >=: led &: (n <=:. 5))))
;;

let create ?data_rate (i : Signal.t I.t) =
  let domain = primary_domain i in
  let spec = Domain.reg_spec domain in
  let sample, pins =
    Accelerometer.create ?data_rate domain ~pins:i.peripherals.accelerometer
  in
  let axis =
    reg spec ~enable:sample.valid (mux2 (lsb i.switches) sample.value.y sample.value.x)
  in
  let samples = reg_fb spec ~enable:sample.valid ~width:8 ~f:(fun d -> d +:. 1) in
  { empty_output with
    leds = bar (position axis)
  ; seven_segment =
      Displays.of_alist
        (module Signal)
        ~count:num_seven_segment
        [ 0, Seven_segment.display_hex ~digits:4 axis
        ; 4, Seven_segment.display_hex ~digits:2 samples
        ]
  }
  |> O.update_peripherals ~f:(fun p -> { p with accelerometer = pins })
;;
