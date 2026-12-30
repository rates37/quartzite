open! Core
open Persistent
open Board

(* The debounce window is 5 cycles at this rate. *)
let slow = { primary_clock with frequency_hz = 1_000 }

let start ?contents ?words () =
  let sim = Sim.create ~clock:slow (create ~spec:slow ?contents ?words) in
  Sim.release_reset sim;
  Sim.cycles sim 1_000;
  sim
;;

let press sim key =
  Sim.press sim key;
  Sim.cycles sim 200;
  Sim.release sim key;
  Sim.cycles sim 200
;;

let show sim name = printf "%s:\n%s\n" name (Sim.to_string sim)

let%expect_test "a save survives a reset, and an erase removes it" =
  let sim = start () in
  show sim "erased flash";
  Sim.set_switches sim 0x2A5;
  press sim 0;
  show sim "saved 2A5";
  Sim.set_switches sim 0x01F;
  press sim 0;
  Sim.set_switches sim 0;
  Sim.reset sim;
  Sim.cycles sim 1_000;
  show sim "saved 01F, then reset";
  press sim 1;
  Sim.cycles sim sector_words;
  show sim "erased";
  Sim.reset sim;
  Sim.cycles sim 1_000;
  show sim "reset again";
  [%expect
    {|
    erased flash:
    SW    ▼▼▼▼▼▼▼▼▼▼      LEDR  ○○○○○○○○○○
    KEY   [ ] [ ]         HEX   [0][0][0][-][-][-]

    saved 2A5:
    SW    ▲▼▲▼▲▼▼▲▼▲      LEDR  ○○○○○○○○○○
    KEY   [ ] [ ]         HEX   [0][0][1][2][A][5]

    saved 01F, then reset:
    SW    ▼▼▼▼▼▼▼▼▼▼      LEDR  ○○○○○○○○○○
    KEY   [ ] [ ]         HEX   [0][0][2][0][1][F]

    erased:
    SW    ▼▼▼▼▼▼▼▼▼▼      LEDR  ○○○○○○○○○○
    KEY   [ ] [ ]         HEX   [0][0][0][-][-][-]

    reset again:
    SW    ▼▼▼▼▼▼▼▼▼▼      LEDR  ○○○○○○○○○○
    KEY   [ ] [ ]         HEX   [0][0][0][-][-][-]
    |}]
;;

let%expect_test "a word written in part is skipped at power-up" =
  let word value = ((lnot value land 0xFFFF) lsl 16) lor value in
  let sim = start ~contents:[ 0, word 0x123; 1, 0xF0FF_0FFF ] () in
  show sim "123, then a partial word";
  [%expect
    {|
    123, then a partial word:
    SW    ▼▼▼▼▼▼▼▼▼▼      LEDR  ○○○○○○○○○○
    KEY   [ ] [ ]         HEX   [0][0][2][1][2][3]
    |}]
;;

let%expect_test "a full log takes no more saves until an erase" =
  let sim = start ~words:2 () in
  List.iter [ 1; 2; 3 ] ~f:(fun value ->
    Sim.set_switches sim value;
    press sim 0);
  show sim "saved 1 and 2, no room for 3";
  press sim 1;
  Sim.cycles sim sector_words;
  press sim 0;
  show sim "erased, then saved 3";
  [%expect
    {|
    saved 1 and 2, no room for 3:
    SW    ▼▼▼▼▼▼▼▼▲▲      LEDR  ○●○○○○○○○○
    KEY   [ ] [ ]         HEX   [0][0][2][0][0][2]

    erased, then saved 3:
    SW    ▼▼▼▼▼▼▼▼▲▲      LEDR  ○○○○○○○○○○
    KEY   [ ] [ ]         HEX   [0][0][1][0][0][3]
    |}]
;;
