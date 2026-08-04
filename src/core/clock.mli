(* clock.mli *)
open! Core

(** A clock input to the FPGA.

    Boards list their oscillators as values of this type. [Constraints] turns them into
    [create_clock] statements in the .sdc, and designs use them to work out how many
    cycles a wall-clock delay comes to. *)

type t =
  { name : string (** SDC clock name, e.g. "clk50". *)
  ; port : string (** Verilog port, e.g. "clock_50". *)
  ; frequency_hz : int
  }
[@@deriving sexp_of, equal]

val period_ns : t -> float

(** How many cycles of [t] fit in a wall-clock span, rounded to nearest.

    Returns an error if the answer would be zero, i.e. the span is shorter than half a
    clock period. Silently returning 0 would give you a counter that never ticks. *)
val cycles_of_span : t -> Time_ns.Span.t -> int Or_error.t

val cycles_of_span_exn : t -> Time_ns.Span.t -> int
