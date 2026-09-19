(* domain.mli *)
open! Core
open Hardcaml

(** A clock, the clear that belongs to it, and the frequency it runs at.

    The three have to agree, and nothing in a signal says which clock it is driven by, so
    a helper given [i.clock] and the frequency of a PLL output builds a counter of the
    wrong length and still compiles, simulates and fits. Passing one [t] instead of three
    arguments removes the mismatch from every call site.

    A design gets the primary domain from [Design.Make]'s [primary_domain], and a derived
    one from [Pll.create] or [Reset.synchronize]. Building one by hand is still possible,
    and is still the one place the frequency can be wrong. *)

type t =
  { clock : Signal.t
  ; clear : Signal.t (** Synchronous to [clock], and active high. *)
  ; spec : Clock.t (** What [clock] runs at. *)
  }

val create : clock:Signal.t -> clear:Signal.t -> spec:Clock.t -> t

(** [Reg_spec.create () ~clock ~clear], for a register in this domain. *)
val reg_spec : t -> Reg_spec.t

(** How many cycles of this domain's clock fit in a wall-clock span, rounded to nearest.
    [Clock.cycles_of_span] against [spec].

    Returns an error if the answer would be zero, i.e. the span is shorter than half a
    clock period. *)
val cycles_of_span : t -> Time_ns.Span.t -> int Or_error.t

val cycles_of_span_exn : t -> Time_ns.Span.t -> int
