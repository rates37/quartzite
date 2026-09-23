open! Core
open Hardcaml

(** A clock with associated clear and its frequency.

    Nothing in a signal recorded which clock drove it. One [t] in place of three
    arguments keeps the three consistent at every call site.

    [Design.Make] provides [primary_domain]. A derived domain comes from [Pll.create] or
    [Reset.synchronize]. A domain built by hand is the only time [spec] can disagree with
    [clock]. *)

type t =
  { clock : Signal.t
  ; clear : Signal.t (** Active high, synchronous to [clock]. *)
  ; spec : Clock.t (** The frequency of [clock]. *)
  }

val create : clock:Signal.t -> clear:Signal.t -> spec:Clock.t -> t

(** [Reg_spec.create () ~clock ~clear], for a register in this domain. *)
val reg_spec : t -> Reg_spec.t

(** Converts a span into cycles of this domain's clock, rounded to the nearest cycle.
    [Clock.cycles_of_span] against [spec]. Returns an error when the span is under half a
    period, since the count would round to zero. *)
val cycles_of_span : t -> Time_ns.Span.t -> int Or_error.t

val cycles_of_span_exn : t -> Time_ns.Span.t -> int
