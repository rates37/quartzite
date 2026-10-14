open! Core
open Hardcaml

(** Small circuits that designs may need.

    Nothing here holds a clock frequency. A helper works in cycles, or takes the clock it
    runs against. That keeps it correct on PLL-derived domains, and lets a test build the
    same design against a slower clock.

    Write new code against [With_domain] at the bottom. One [Domain.t] carries the clock,
    clear and frequency together. [Design.Make] re-exports that module with a
    [primary_domain] to pass it. The helpers taking [clock_spec], [clock] and [clear]
    separately are earlier form and are deprecated and will be removed soon. *)

(** Counts up by one per enabled cycle, wrapping at [2 ^ width]. *)
val free_running_counter
  :  clock:Signal.t
  -> clear:Signal.t
  -> enable:Signal.t
  -> width:int
  -> Signal.t

(** A one-cycle pulse every [cycles] cycles. Raises if below one cycle. [cycles = 1] is a
    constant high. *)
val strobe : clock:Signal.t -> clear:Signal.t -> cycles:int -> Signal.t

(** TODO: deprecated. *)
val strobe_hz
  :  clock_spec:Clock.t
  -> clock:Signal.t
  -> clear:Signal.t
  -> hz:float
  -> Signal.t
[@@deprecated "use [With_domain.strobe_hz], which takes the clock and its rate together"]

(** 5 ms: how long an input must hold a value before [debounce] passes it on, and how long a
    mechanical contact is assumed to bounce. [Board_sim.press ~bounce] generates bounces of
    this length. *)
val default_debounce_window : Time_ns.Span.t

(** 50 ms, how long [pulse_stretcher] holds its output by default. *)
val default_pulse_span : Time_ns.Span.t

(** TODO: deprecated. *)
val debounce
  :  ?window:Time_ns.Span.t
  -> clock_spec:Clock.t
  -> clock:Signal.t
  -> clear:Signal.t
  -> Signal.t
  -> Signal.t
[@@deprecated "use [With_domain.debounce], which takes the clock and its rate together"]

(** High for one cycle after [input] goes from low to high. *)
val rising_edge : clock:Signal.t -> clear:Signal.t -> Signal.t -> Signal.t

(** High for one cycle after [input] goes from high to low. *)
val falling_edge : clock:Signal.t -> clear:Signal.t -> Signal.t -> Signal.t

(** TODO: deprecated. *)
val key_pressed
  :  ?window:Time_ns.Span.t
  -> clock_spec:Clock.t
  -> clock:Signal.t
  -> clear:Signal.t
  -> Signal.t
  -> Signal.t
[@@deprecated
  "use [With_domain.key_pressed], which takes the clock and its rate together"]

(** TODO: deprecated. *)
val pulse_stretcher
  :  ?span:Time_ns.Span.t
  -> clock_spec:Clock.t
  -> clock:Signal.t
  -> clear:Signal.t
  -> Signal.t
  -> Signal.t
[@@deprecated
  "use [With_domain.pulse_stretcher], which takes the clock and its rate together"]

(** A pulse-width modulated output, high while a free-running [bits]-wide counter is below
    [duty]. The period is [2 ^ bits] cycles and the duty cycle is [duty / 2 ^ bits].

    [duty] must be [bits] wide, and raises otherwise. Zero is constant low. The largest
    value, [2 ^ bits - 1], is high for all but one cycle of the period, full scale is not
    a constant high.

    Driving an LED at 50 MHz, [bits = 8] is a 195 kHz carrier, well above anything
    visible. *)
val pwm : clock:Signal.t -> clear:Signal.t -> bits:int -> duty:Signal.t -> Signal.t

(** [stages] registers in series off [spec], each named [name_0], [name_1] and so on so the
    fit report can be read against the design, and each carrying [preserve] and [dont_merge]
    so Quartus cannot merge the chain into the one register it resembles.

    [stages] is used as given. A caller with a minimum enforces it. *)
val register_chain
  :  (module Attribute_intf.S)
  -> spec:Reg_spec.t
  -> name:string
  -> stages:int
  -> Signal.t
  -> Signal.t

(** A chain of [stages] registers, two by default, for taking a signal into [clock]'s domain
    from another.

    There is no clear. A register held in reset resolves nothing.

    One bit only, and raises on anything wider. Synchronising a bus bit by bit gives each bit
    its own arrival cycle, so the destination reads values the source never held. Use
    [Hardcaml.Async_fifo] for a bus, or split it with [bits_lsb] and synchronise each bit
    separately only where the bits mean nothing to each other, such as a bank of switches.

    Two registers absorb a metastable sample. They do not make the crossing correct on their
    own: a pulse shorter than a destination clock period can still be missed, which is what
    [pulse_stretcher] on the source side is for. *)
val synchronizer
  :  ?stages:int
  -> (module Attribute_intf.S)
  -> clock:Signal.t
  -> Signal.t
  -> Signal.t

(** TODO: rewrite this docs, after removing deprecated functions

    [strobe_hz ~clock_spec:primary_clock ~clock:pixel_clock ~hz:1.0] counts 50 million cycles
    of a 25 MHz clock and ticks once every two seconds.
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

  (** The domain is the destination. Its [clear] is unused. *)
  val synchronizer
    :  ?stages:int
    -> (module Attribute_intf.S)
    -> domain:Domain.t
    -> Signal.t
    -> Signal.t
end
