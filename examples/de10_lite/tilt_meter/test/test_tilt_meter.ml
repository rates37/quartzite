open! Core
open Tilt_meter
open Board
module Model = Quartzite_drivers.Adxl345_model

(* At 400 samples a second, a sample every 125,000 cycles. *)
let%expect_test "tilting sweeps the bar, and SW0 picks the axis" =
  let sim = Sim.create_simple (create ~data_rate:Hz_400) in
  let chip = Model.create ~clock_hz:50_000_000 () in
  Sim.attach sim (fun o i ->
    Accelerometer.Model.model chip o.accelerometer i.accelerometer);
  Sim.release_reset sim;
  List.iter
    [ "level", 0.0, 0.0, false
    ; "x at 0.5 g", 0.5, 0.0, false
    ; "x at -1 g", -1.0, 0.0, false
    ; "y at 0.75 g, SW0 up", -1.0, 0.75, true
    ]
    ~f:(fun (name, x, y, sw0) ->
      Model.set_acceleration chip ~x ~y ~z:1.0;
      Sim.set_switch sim 0 sw0;
      Sim.cycles sim 300_000;
      printf "%s:\n%s\n" name (Sim.to_string sim));
  [%expect
    {|
    level:
    SW    ▼▼▼▼▼▼▼▼▼▼      LEDR  ○○○○●○○○○○
    KEY   [ ] [ ]         HEX   [0][2][0][0][0][0]

    x at 0.5 g:
    SW    ▼▼▼▼▼▼▼▼▼▼      LEDR  ○○●●●○○○○○
    KEY   [ ] [ ]         HEX   [0][4][0][0][8][0]

    x at -1 g:
    SW    ▼▼▼▼▼▼▼▼▼▼      LEDR  ○○○○●●●●●●
    KEY   [ ] [ ]         HEX   [0][7][F][F][0][0]

    y at 0.75 g, SW0 up:
    SW    ▼▼▼▼▼▼▼▼▼▲      LEDR  ○●●●●○○○○○
    KEY   [ ] [ ]         HEX   [0][9][0][0][C][0]
    |}]
;;
