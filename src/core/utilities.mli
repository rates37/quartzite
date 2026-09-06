(* utilities.mli *)
open! Base
open Hardcaml

(** Small pieces that designs need over and over.

    Nothing here knows a clock frequency, so everything is in cycles. [Design.Make] wraps
    these up with the board's own clock so a design can ask for a rate in hertz instead. *)

(** Counts up by one per enabled cycle, wrapping at [2 ^ width]. *)
val free_running_counter
  :  clock:Signal.t
  -> clear:Signal.t
  -> enable:Signal.t
  -> width:int
  -> Signal.t

(** A one-cycle pulse every [cycles] clock cycles. Raises if [cycles] is less than one.

    [cycles = 1] gives you a constant high rather than a pulse (which is what a pulse
    every single cycle actually is). *)
val strobe : clock:Signal.t -> clear:Signal.t -> cycles:int -> Signal.t
