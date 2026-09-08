(* utilities.mli *)
open! Core
open Hardcaml

(** Small pieces that designs need over and over.

    Nothing here holds a clock frequency of its own. A helper works in cycles, or takes
    the clock it runs against as [clock_spec]. That keeps it correct on a PLL-derived
    domain, and lets a test build the same design against a slower clock. [Design.Make]
    re-exports this module and the board's [primary_clock] to pass to it. *)

(** Counts up by one per enabled cycle, wrapping at [2 ^ width]. *)
val free_running_counter
  :  clock:Signal.t
  -> clear:Signal.t
  -> enable:Signal.t
  -> width:int
  -> Signal.t

(** A one-cycle pulse every [cycles] clock cycles. Raises if [cycles] is less than one.

    [cycles = 1] gives you a constant high rather than a pulse (what a pulse
    every single cycle actually is). *)
val strobe : clock:Signal.t -> clear:Signal.t -> cycles:int -> Signal.t

(** A one-cycle pulse [hz] times a second: [strobe_hz ~hz:1.0] rather than
    [strobe ~cycles:50_000_000].

    [clock_spec] is the clock [clock] runs at, and is a parameter rather than the board's
    primary clock for two reasons. It makes this correct on a PLL-derived domain,
    where the frequency is not the board's. It is also what makes a design testable: at
    50 MHz one tick of a 1 Hz strobe is 50 million cycles, so a test builds the design
    with a deliberately slow [clock_spec] and simulates a hundred cycles instead. A design
    that runs at the board's clock passes [Design.Make]'s [primary_clock].

    Rounds to the nearest whole number of cycles, and raises if the period is shorter than
    half a clock period. *)
val strobe_hz
  :  clock_spec:Clock.t
  -> clock:Signal.t
  -> clear:Signal.t
  -> hz:float
  -> Signal.t
