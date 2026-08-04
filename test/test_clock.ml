open! Core
open Quartzite

(* Period is a whole number of nanoseconds, so conversions are exact *)
let clk50 = { Clock.name = "clk50"; port = "max10_clk1_50"; frequency_hz = 50_000_000 }

(* Period is not a whole number of nanoseconds, so will round during conversions *)
let clk27 = { Clock.name = "clk27"; port = "clk27"; frequency_hz = 27_000_000 }

let show clock span =
  printf !"%{Time_ns.Span} -> " span;
  match Clock.cycles_of_span clock span with
  | Ok cycles -> printf "%d cycles\n" cycles
  | Error error -> print_s [%sexp (error : Error.t)]
;;

let%expect_test "[period_ns]" =
  List.iter [ clk50; clk27 ] ~f:(fun clock ->
    printf "%s: %.6f ns\n" clock.name (Clock.period_ns clock));
  [%expect
    {|
    clk50: 20.000000 ns
    clk27: 37.037037 ns
    |}]
;;

let%expect_test "spans that are a integer number of cycles" =
  List.iter
    ~f:(show clk50)
    Time_ns.Span.[ of_ms 1.; of_ms 20.; of_us 1.; of_ns 20.; of_sec 1. ];
  [%expect
    {|
    1ms -> 50000 cycles
    20ms -> 1000000 cycles
    1us -> 50 cycles
    20ns -> 1 cycles
    1s -> 50000000 cycles
    |}]
;;

let%expect_test "rounds to nearest, tie breaks away from zero" =
  (* 27MHz: one cycle is 37.037ns, so these straddle the 1- and 2-cycle boundaries. *)
  List.iter ~f:(show clk27) Time_ns.Span.[ of_ns 37.; of_ns 38.; of_ns 55.; of_ns 56. ];
  (* 50MHz: 30ns exactly 1.5 cycles*)
  List.iter ~f:(show clk50) Time_ns.Span.[ of_ns 29.; of_ns 30.; of_ns 31. ];
  [%expect
    {|
    37ns -> 1 cycles
    38ns -> 1 cycles
    55ns -> 1 cycles
    56ns -> 2 cycles
    29ns -> 1 cycles
    30ns -> 2 cycles
    31ns -> 2 cycles
    |}]
;;

let%expect_test "spans shorter than half a cycle are an error" =
  (* Half of a 50MHz cycle is 10ns; half of a 27MHz cycle is 18.5ns. *)
  show clk50 (Time_ns.Span.of_ns 10.);
  (* fine *)
  show clk50 (Time_ns.Span.of_ns 9.);
  (* error *)
  show clk50 Time_ns.Span.zero;
  (* error *)
  show clk27 (Time_ns.Span.of_ns 19.);
  (* fine *)
  show clk27 (Time_ns.Span.of_ns 18.);
  (* error *)
  [%expect
    {|
    10ns -> 1 cycles
    9ns -> ("Span rounds to zero cycles"
     (clock ((name clk50) (port max10_clk1_50) (frequency_hz 50000000)))
     (span 9ns) (period_ns 20))
    0s -> ("Span rounds to zero cycles"
     (clock ((name clk50) (port max10_clk1_50) (frequency_hz 50000000)))
     (span 0s) (period_ns 20))
    19ns -> 1 cycles
    18ns -> ("Span rounds to zero cycles"
     (clock ((name clk27) (port clk27) (frequency_hz 27000000))) (span 18ns)
     (period_ns 37.037037037037038))
    |}]
;;

let%expect_test "[cycles_of_span_exn] raises rather than returning zero" =
  (match Clock.cycles_of_span_exn clk50 (Time_ns.Span.of_ns 5.) with
   | cycles -> printf "unexpectedly returned %d\n" cycles
   | exception exn -> print_s [%sexp (exn : exn)]);
  [%expect
    {|
    ("Span rounds to zero cycles"
     (clock ((name clk50) (port max10_clk1_50) (frequency_hz 50000000)))
     (span 5ns) (period_ns 20))
    |}]
;;

let%expect_test "a clock with no positive frequency is an error" =
  show { clk50 with frequency_hz = 0 } (Time_ns.Span.of_ms 1.);
  show { clk50 with frequency_hz = -1 } (Time_ns.Span.of_ms 1.);
  [%expect
    {|
    1ms -> ("Clock frequency must be positive"
     (clock ((name clk50) (port max10_clk1_50) (frequency_hz 0))))
    1ms -> ("Clock frequency must be positive"
     (clock ((name clk50) (port max10_clk1_50) (frequency_hz -1))))
    |}]
;;
