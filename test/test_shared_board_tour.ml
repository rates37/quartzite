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
      (Board_tour_de10_lite.Board_tour.create
         ~spec:(slow Quartzite_de10_lite.De10_lite.primary_clock))
  in
  Sim.release_reset sim;
  Shared.board_tour
    (module Sim)
    sim
    ~num_switches:Quartzite_de10_lite.De10_lite.num_switches
    ~num_seven_segment:Quartzite_de10_lite.De10_lite.num_seven_segment;
  [%expect {| |}]
;;

let%expect_test "the DE2-115 board tour suite passes in simulation" =
  let module Sim = Board_sim.Make (Quartzite_de2_115.De2_115) in
  let sim =
    Sim.create_simple
      ~clock:(slow Quartzite_de2_115.De2_115.primary_clock)
      (Board_tour_de2_115.Board_tour.create
         ~spec:(slow Quartzite_de2_115.De2_115.primary_clock))
  in
  Sim.release_reset sim;
  Shared.board_tour
    (module Sim)
    sim
    ~num_switches:Quartzite_de2_115.De2_115.num_switches
    ~num_seven_segment:Quartzite_de2_115.De2_115.num_seven_segment;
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
  (match
     Shared.board_tour
       (module Board.Sim)
       sim
       ~num_switches:Quartzite_de10_lite.De10_lite.num_switches
       ~num_seven_segment:Quartzite_de10_lite.De10_lite.num_seven_segment
   with
   | () -> print_endline "no error raised"
   | exception exn -> print_s [%sexp (exn : exn)]);
  [%expect
    {|
    ("Shared board test failed" (test switches_mirror) (what leds) (actual 0)
     (expected 420))
    |}]
;;
