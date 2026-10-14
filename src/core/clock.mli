open! Core

(** A clock input to the FPGA, usually an on-board board oscillator.

    [Constraints] writes a create_clock line for each one into the .sdc. Designs use the
    frequency to convert wall-clock times into cycle counts. *)

type t =
  { name : string (** The clock name in the .sdc, e.g., ["clk50"]. *)
  ; port : string (** The top-level Verilog port, e.g., ["clock_50"]. *)
  ; frequency_hz : int
  }
[@@deriving sexp_of, equal]

val period_ns : t -> float

(** Converts a span into a number of cycles of [t], rounded to the nearest integer cycle.
    Returns an error when the frequency is not positive, and when the span is under half
    a period, the count rounds to zero. *)
val cycles_of_span : t -> Time_ns.Span.t -> int Or_error.t

val cycles_of_span_exn : t -> Time_ns.Span.t -> int
