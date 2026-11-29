open! Base
open Hardcaml

(** Holds a clock domain reset until it is safe to run.

    A domain clocked by a board oscillator runs as soon as configuration finishes, so a
    counter is enough. A domain clocked by a PLL output has no clock until the PLL locks,
    so a counter there does not count and its output is whatever the registers powered up
    as. *)

(** The number of cycles [power_on] holds its output high. [Rtl_generator] exposes it as
    [power_on_reset_cycles], which [Board_sim] uses. *)
val power_on_cycles : int

(** The reset for a domain clocked by a board oscillator: a saturating counter, high for
    [power_on_cycles] cycles and low afterwards.

    The counter doesn't need a dedicated reset, because Intel FPGAs initialise every
    register at configuration. *)
val power_on : clock:Signal.t -> Signal.t

(** The domain for a clock that only runs once a PLL locks. The clear is asserted
    asynchronously when [locked] goes low, and released [stages] clock edges after it goes
    high.

    [Pll.create] builds this for each of its outputs so does not need to be explicitly
    called.

    Asynchronous assertion is necessary because a PLL losing lock stops the output clock.
    Synchronous release keeps every register in the domain leaving reset on the same
    cycle.

    The register chain also carries a synchronous clear. Cyclesim applies a reset value
    at time zero instead of modelling an asynchronous reset as a level, and without the
    clear a simulated design leaves reset two cycles in whatever [locked] does. In
    hardware the two are redundant.

    [spec] is the frequency that [clock] runs at. For a PLL output, that is an entry of
    [Pll.Config.output_clocks], not the requested frequency.

    [stages] defaults to 2, enough to absorb a metastable sample. The chain carries
    [preserve] and [dont_merge] attributes to ensure Quartus doesn't merge it into one
    register, which is why the device's attribute module is a parameter.

    [power_on] is not an alternative here. Its counter does not run until the PLL locks,
    so it would release the domain at an arbitrary time after lock, or never. *)
val synchronize
  :  ?stages:int
  -> (module Attribute_intf.S)
  -> clock:Signal.t
  -> spec:Clock.t
  -> locked:Signal.t
  -> Domain.t
