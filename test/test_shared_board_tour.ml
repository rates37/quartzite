(* The hardware-in-the-loop suites in test_hardware/shared.ml against [Board_sim] only.
   [dune build @hardware] runs the same functions against the real boards. *)

open! Core
open Quartzite
open Hardware_shared

let slow (clock : Clock.t) = { clock with frequency_hz = 1_000 }

let%expect_test "the DE10-Lite board tour suite passes in simulation" =
  let module Sim = Board_sim.Make (Quartzite_de10_lite.De10_lite) in
  let sim =
    Sim.create_simple
      ~clock:(slow Quartzite_de10_lite.De10_lite.primary_clock)
      (Board_tour.create ~spec:(slow Quartzite_de10_lite.De10_lite.primary_clock))
  in
  Sim.release_reset sim;
  Shared.de10_lite_board_tour (module Sim) sim;
  [%expect {| |}]
;;

let%expect_test "the DE2-115 board tour suite passes in simulation" =
  let module Sim = Board_sim.Make (Quartzite_de2_115.De2_115) in
  let sim =
    Sim.create_simple
      ~clock:(slow Quartzite_de2_115.De2_115.primary_clock)
      (Board_tour_de2_115.Board_tour.create
         ~spec:(slow Quartzite_de2_115.De2_115.primary_clock)
         ~other_specs:
           (Quartzite_de2_115.Clocks.map Quartzite_de2_115.Clocks.clocks ~f:slow))
  in
  Sim.release_reset sim;
  Shared.de2_115_board_tour (module Sim) sim;
  [%expect {| |}]
;;

(* A negative control: the suite fails when the design does not mirror the switches. *)
let%expect_test "a suite fails against a design that does not behave" =
  let module Board = Design.Make (Quartzite_de10_lite.De10_lite) in
  let sim =
    Board.Sim.create_simple ~clock:(slow Board.primary_clock) (fun (_ : _ Board.I.t) ->
      Board.empty_output)
  in
  Board.Sim.release_reset sim;
  (match Shared.de10_lite_board_tour (module Board.Sim) sim with
   | () -> print_endline "no error raised"
   | exception exn -> print_s [%sexp (exn : exn)]);
  [%expect
    {|
    ("Shared board test failed" (test switches_mirror) (what leds) (actual 0)
     (expected 422))
    |}]
;;
