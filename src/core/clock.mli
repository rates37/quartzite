(* clock.mli *)
(** A clock input to the FPGA. Boards declare their oscillators as values of this type
    [Constraints] turns them into [create_clock] statements and designed use them to
    convert wall clock spans in to cycles.
*)
open! Core

type t =
  { name : string (** SDC clock name, e.g., "clk50"*)
  ; port : string (** Verilog port, e.g., "max_10_clk1_50"*)
  ; frequency_hz : int
  }
[@@deriving sexp_of, equal]

val period_ns : t -> float

(** Cycles of [t] in a wall clock span. Rounds to nearest.
     Errors if the result would be zero *)
val cycles_of_span : t -> Time_ns.Span.t -> int Or_error.t

val cycles_of_span_exn : t -> Time_ns.Span.t -> int
