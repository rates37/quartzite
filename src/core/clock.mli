open! Core

type t =
  { name : string
  ; port : string
  ; frequency_hz : int
  }
[@@deriving sexp_of, equal]

val period_ns : t -> float
val cycles_of_span : t -> Time_ns.Span.t -> int Or_error.t
val cycles_of_span_exn : t -> Time_ns.Span.t -> int
