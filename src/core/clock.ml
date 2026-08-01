(* clock.ml *)
open! Core

type t =
  { name : string
  ; port : string
  ; frequency_hz : int
  }
[@@deriving sexp_of, equal]

let period_ns t = 1e9 /. Float.of_int t.frequency_hz

let cycles_of_span t span =
  if t.frequency_hz <= 0
  then Or_error.error_s [%message "Clock frequency must be positive" ~clock:(t : t)]
  else (
    let ns = Time_ns.Span.to_ns span in
    let cycles = Float.iround_nearest_exn (ns *. Float.of_int t.frequency_hz /. 1e9) in
    if cycles = 0
    then
      Or_error.error_s
        [%message
          "Span rounds to zero cycles"
            ~clock:(t : t)
            ~(span : Time_ns.Span.t)
            ~period_ns:(period_ns t : float)]
    else Ok cycles)
;;

let cycles_of_span_exn t span = Or_error.ok_exn (cycles_of_span t span)
