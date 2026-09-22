open! Core
open Hardcaml

type t =
  { clock : Signal.t
  ; clear : Signal.t
  ; spec : Clock.t
  }

val create : clock:Signal.t -> clear:Signal.t -> spec:Clock.t -> t
val reg_spec : t -> Reg_spec.t
val cycles_of_span : t -> Time_ns.Span.t -> int Or_error.t
val cycles_of_span_exn : t -> Time_ns.Span.t -> int
