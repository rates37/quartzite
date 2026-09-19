(* utilities.mli *)
open! Core
open Hardcaml

(** Small pieces that designs need over and over.

    Nothing here holds a clock frequency of its own. A helper works in cycles, or takes
    the clock it runs against. That keeps it correct on a PLL-derived domain, and lets a
    test build the same design against a slower clock.

    [With_domain] at the bottom is the form to write new code against: one [Domain.t]
    carries the clock, its clear and its frequency together, so a helper cannot be given
    the frequency of one clock and the signal of another. [Design.Make] re-exports this
    module and a [primary_domain] to pass to it. The helpers that take [clock_spec],
    [clock] and [clear] separately are the earlier form and are deprecated. *)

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
[@@deprecated "use [With_domain.strobe_hz], which takes the clock and its rate together"]

(** How long an input has to hold a value before [debounce] passes it on, and how long a
    mechanical contact is assumed to chatter for. [Board_sim.press ~bounce] generates
    chatter of this length, so a test of a debounced design and the default it is testing
    against are the same number. *)
val default_debounce_window : Time_ns.Span.t

(** How long [pulse_stretcher] holds its output by default. *)
val default_pulse_span : Time_ns.Span.t

(** Passes [input] through once it has held the same value for [window], which defaults to
    [default_debounce_window]. A contact that chatters for less than that produces one
    output transition instead of several.

    The output lags the input by [window], so this costs a few milliseconds of latency on
    a button and is the wrong tool for anything faster. A window shorter than one clock
    period leaves a single register and no debouncing.

    [clock_spec] is the clock [clock] runs at; see [strobe_hz] for why it is a
    parameter. *)
val debounce
  :  ?window:Time_ns.Span.t
  -> clock_spec:Clock.t
  -> clock:Signal.t
  -> clear:Signal.t
  -> Signal.t
  -> Signal.t
[@@deprecated "use [With_domain.debounce], which takes the clock and its rate together"]

(** High for one cycle after [input] goes from low to high. One bit in, one bit out. *)
val rising_edge : clock:Signal.t -> clear:Signal.t -> Signal.t -> Signal.t

(** High for one cycle after [input] goes from high to low. *)
val falling_edge : clock:Signal.t -> clear:Signal.t -> Signal.t -> Signal.t

(** A debounced key press as a single-cycle pulse: [debounce] followed by [rising_edge].

    This is what a design counting button presses wants. An edge detector on the raw pin
    works in simulation and counts three or four presses per press on a board, because the
    contact chatters and nothing in the design absorbs it.

    The pulse arrives [window] after the physical press, since the debouncer has to see
    the level hold before it believes it. *)
val key_pressed
  :  ?window:Time_ns.Span.t
  -> clock_spec:Clock.t
  -> clock:Signal.t
  -> clear:Signal.t
  -> Signal.t
  -> Signal.t
[@@deprecated
  "use [With_domain.key_pressed], which takes the clock and its rate together"]

(** Holds the output high for [span] after [input] goes high, so a one-cycle event is
    visible on an LED. At 50 MHz a cycle is 20 ns, which no eye resolves.

    [span] defaults to [default_pulse_span]. A pulse arriving while the output is still
    high restarts the count rather than being dropped. *)
val pulse_stretcher
  :  ?span:Time_ns.Span.t
  -> clock_spec:Clock.t
  -> clock:Signal.t
  -> clear:Signal.t
  -> Signal.t
  -> Signal.t
[@@deprecated
  "use [With_domain.pulse_stretcher], which takes the clock and its rate together"]

(** A pulse-width modulated output: high while a free-running [bits]-wide counter is below
    [duty], so the period is [2 ^ bits] cycles and the duty cycle is [duty / 2 ^ bits].

    [duty] has to be [bits] wide. Zero gives a constantly low output. The largest value,
    [2 ^ bits - 1], gives high for all but one cycle of the period, so a full-scale
    [duty] is not quite a constant high. Raises if the widths disagree.

    Driving an LED at 50 MHz, [bits = 8] is a 195 kHz carrier, far above anything
    visible. *)
val pwm : clock:Signal.t -> clear:Signal.t -> bits:int -> duty:Signal.t -> Signal.t

(** [stages] registers in series off [spec], each carrying [preserve] and [dont_merge] so
    that Quartus cannot merge the chain back into the one register it looks like, and each
    named [name_0], [name_1] and so on, so the fit report can be read against the design.

    The building block under [synchronizer] and [Reset.synchronize]. The two differ in
    what they shift in and in what the register spec resets, so they pass a different
    [input] and a different [spec] and share everything else. Call it directly only for a
    third kind of chain. The attribute module for the device is a parameter because core
    names no device.

    [stages] is taken as given: a caller that has a minimum enforces it itself. *)
val register_chain
  :  (module Attribute_intf.S)
  -> spec:Reg_spec.t
  -> name:string
  -> stages:int
  -> Signal.t
  -> Signal.t

(** A chain of [stages] registers, default two, for taking a signal into the [clock]
    domain from somewhere else. Never cross a clock domain without one.

    Each register carries [preserve] and [dont_merge], which is what stops Quartus merging
    the chain back into the single register it looks like. The attribute module for the
    device is passed in because core names no device. There is no clear: a register held
    in reset resolves nothing.

    One bit only, and it raises on anything wider. Synchronising a bus bit by bit gives
    each bit its own arrival cycle, so the destination reads values the source never
    held. Use [Hardcaml.Async_fifo] for a bus, or split it with [bits_lsb] and synchronise
    each bit separately only where the bits mean nothing to each other, such as a bank of
    switches.

    Two registers absorb a metastable sample. They do not make the crossing correct on
    their own: a pulse shorter than a destination clock period can still be missed, which
    is what [pulse_stretcher] on the source side is for. *)
val synchronizer
  :  ?stages:int
  -> (module Attribute_intf.S)
  -> clock:Signal.t
  -> Signal.t
  -> Signal.t

(** Every helper above against one [Domain.t], which carries the clock, the clear that
    belongs to it and the frequency it runs at.

    The documentation above applies unchanged, except that a helper timed in wall-clock
    units converts against the frequency of the clock driving it, since the two arrive
    together. [strobe_hz ~clock_spec:primary_clock ~clock:pixel_clock ~hz:1.0] counts 50
    million cycles of a 25 MHz clock and ticks once every two seconds.
    [With_domain.strobe_hz ~domain ~hz:1.0] has no second clock to name.

    A design gets its domains from [Design.Make]'s [primary_domain] and from [Pll.create],
    which returns one per output clock. *)
module With_domain : sig
  val free_running_counter : domain:Domain.t -> enable:Signal.t -> width:int -> Signal.t
  val strobe : domain:Domain.t -> cycles:int -> Signal.t
  val strobe_hz : domain:Domain.t -> hz:float -> Signal.t
  val debounce : ?window:Time_ns.Span.t -> domain:Domain.t -> Signal.t -> Signal.t
  val rising_edge : domain:Domain.t -> Signal.t -> Signal.t
  val falling_edge : domain:Domain.t -> Signal.t -> Signal.t
  val key_pressed : ?window:Time_ns.Span.t -> domain:Domain.t -> Signal.t -> Signal.t
  val pulse_stretcher : ?span:Time_ns.Span.t -> domain:Domain.t -> Signal.t -> Signal.t
  val pwm : domain:Domain.t -> bits:int -> duty:Signal.t -> Signal.t

  (** The domain's [clear] is unused: a synchroniser has none, for the reason given
      above. *)
  val synchronizer
    :  ?stages:int
    -> (module Attribute_intf.S)
    -> domain:Domain.t
    -> Signal.t
    -> Signal.t
end
