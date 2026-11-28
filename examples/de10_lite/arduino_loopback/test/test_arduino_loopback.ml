open! Core
open Arduino_loopback
open Board

let pin = Arduino.Pin.of_index

(* The pull-ups read 1 on a pin nothing drives. A short phase keeps the scans quick. *)
let run steps =
  let sim = Sim.create_simple (create ~phase_cycles:16) in
  let header = Arduino.Sim.create ~undriven:true () in
  Sim.attach sim (fun o i -> Arduino.Sim.model header o.arduino i.arduino);
  Sim.release_reset sim;
  List.iter steps ~f:(fun (name, wires, sw0) ->
    List.iter wires ~f:(fun (a, b) -> Arduino.Sim.jumper header (pin a) (pin b));
    Sim.set_switch sim 0 sw0;
    (* Two scans of 16 pins, low and high phases. *)
    Sim.cycles sim (2 * 16 * 2 * 16);
    printf "%s:\n%s\n" name (Sim.to_string sim))
;;

let%expect_test "one wire moved across the header passes every pin" =
  run
    [ "no wire", [], false
    ; "a wire on 0 and 1", [ 0, 1 ], false
    ; "and on 2 and 3", [ 2, 3 ], false
    ; "then 4 to 15 in pairs", [ 4, 5; 6, 7; 8, 9; 10, 11; 12, 13; 14, 15 ], false
    ; "SW0 up for pins 10 to 15", [], true
    ];
  [%expect
    {|
    no wire:
    SW    ▼▼▼▼▼▼▼▼▼▼      LEDR  ○○○○○○○○○○
    KEY   [ ] [ ]         HEX   [-][-][-][ ][0][0]

    a wire on 0 and 1:
    SW    ▼▼▼▼▼▼▼▼▼▼      LEDR  ○○○○○○○○●●
    KEY   [ ] [ ]         HEX   [0][-][1][ ][0][2]

    and on 2 and 3:
    SW    ▼▼▼▼▼▼▼▼▼▼      LEDR  ○○○○○○●●●●
    KEY   [ ] [ ]         HEX   [0][-][1][ ][0][4]

    then 4 to 15 in pairs:
    SW    ▼▼▼▼▼▼▼▼▼▼      LEDR  ●●●●●●●●●●
    KEY   [ ] [ ]         HEX   [0][-][1][ ][1][6]

    SW0 up for pins 10 to 15:
    SW    ▼▼▼▼▼▼▼▼▼▲      LEDR  ○○○○●●●●●●
    KEY   [ ] [ ]         HEX   [0][-][1][ ][1][6]
    |}]
;;

(* As a broken pin would look: pins 4 and 5 never join a wire, so neither passes. *)
let%expect_test "pins with no wire stay unlit" =
  run
    [ "every pair but 4 and 5", [ 0, 1; 2, 3; 6, 7; 8, 9; 10, 11; 12, 13; 14, 15 ], false
    ];
  [%expect
    {|
    every pair but 4 and 5:
    SW    ▼▼▼▼▼▼▼▼▼▼      LEDR  ●●●●○○●●●●
    KEY   [ ] [ ]         HEX   [0][-][1][ ][1][4]
    |}]
;;
