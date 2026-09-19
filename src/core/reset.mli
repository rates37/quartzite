(* reset.mli *)
open! Base
open Hardcaml

(** How a clock domain gets held in reset until it is safe to run.

    A domain clocked by a board oscillator is running the moment configuration finishes,
    so a counter is enough. A domain clocked by a PLL output has no clock at all until
    the PLL locks, so a counter there never counts and the reset it produces is whatever
    the registers powered up as. *)

(** How long [power_on] holds its output high, in cycles of the clock it is given.
    [Board_sim.release_reset] reads this rather than repeating the number. *)
val power_on_cycles : int

(** Reset for a domain clocked by a board oscillator: a saturating counter, high for
    [power_on_cycles] cycles and low forever after.

    This is correct because Intel FPGAs initialise every register at configuration, so the
    counter starts from zero with no reset of its own. *)
val power_on : clock:Signal.t -> Signal.t

(** The domain clocked by a PLL output: [clock], the frequency [spec] says it runs at, and
    a clear asserted asynchronously as soon as [locked] goes low and released
    synchronously [stages] clock edges after it goes high.

    [spec] is the frequency [clock] actually runs at, which for a PLL output is an entry
    of [Pll.Config.output_clocks] and not the frequency that was requested.
    [Pll.create] builds this domain for every output, so calling this directly is for a
    clock that arrives some other way.

    Asynchronous assertion has to work without a clock, since a PLL losing lock takes
    its output clock with it. Synchronous release stops every register in the domain
    coming out of reset on a different cycle.

    The chain carries a synchronous clear saying the same thing as the asynchronous
    reset, because Cyclesim applies a reset value at time zero rather than modelling an
    asynchronous reset as a level. Without it a simulated design leaves reset two cycles
    in regardless of [locked]. The two are redundant in hardware.

    [stages] defaults to 2, the usual depth for absorbing a metastable sample. The chain
    carries [preserve] and [dont_merge], which is what stops Quartus merging it back into
    one register, so the attribute module for the device has to be passed in. Core names
    no device, which is why this is a first-class module rather than a dependency.

    [power_on] is not an alternative. Its counter is not clocked until the PLL locks,
    so it would release the domain from reset at an arbitrary point after lock, or
    not at all. *)
val synchronize
  :  ?stages:int
  -> (module Attribute_intf.S)
  -> clock:Signal.t
  -> spec:Clock.t
  -> locked:Signal.t
  -> Domain.t
