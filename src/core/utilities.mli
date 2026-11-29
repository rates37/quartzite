open! Core
open Hardcaml

(** Small circuits that designs may need.

    Nothing here holds a clock frequency. A helper works in cycles, or takes the clock it
    runs against. That keeps it correct on PLL-derived domains, and lets a test build the
    same design against a slower clock.

    The helpers at the top take [clock] and [clear] and count in cycles. [With_domain] at
    the bottom has each of them, plus the ones that count in time ([strobe_hz],
    [debounce], [key_pressed], [pulse_stretcher]), taking one [Domain.t] that holds the
    clock, clear, its frequency. A design gets its domains from [Design.Make]'s
    [primary_domain] and from [Pll.create], which returns one per output clock. *)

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

(** 5 ms: how long an input must hold a value before [With_domain.debounce] passes it on,
    and how long a mechanical contact is assumed to bounce. [Board_sim.press ~bounce]
    generates bounces of this length. *)
val default_debounce_window : Time_ns.Span.t

(** 50 ms, how long [With_domain.pulse_stretcher] holds its output by default. *)
val default_pulse_span : Time_ns.Span.t

(** High for one cycle after [input] goes from low to high. *)
val rising_edge : clock:Signal.t -> clear:Signal.t -> Signal.t -> Signal.t

(** High for one cycle after [input] goes from high to low. *)
val falling_edge : clock:Signal.t -> clear:Signal.t -> Signal.t -> Signal.t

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
    [With_domain.pulse_stretcher] on the source side is for. *)
val synchronizer
  :  ?stages:int
  -> (module Attribute_intf.S)
  -> clock:Signal.t
  -> Signal.t
  -> Signal.t

(** The helpers above, each taking its clock and clear from a [Domain.t], and the helpers
    that count in time, which need the domain's frequency to turn a span into cycles.

    A span is counted in cycles of the domain's clock. For example, [strobe_hz ~domain ~hz:1.0]
    will tick once a second on a 50 MHz clock domain, and on a 25 MHz domain alike. *)
module With_domain : sig
  val free_running_counter : domain:Domain.t -> enable:Signal.t -> width:int -> Signal.t
  val strobe : domain:Domain.t -> cycles:int -> Signal.t

  (** A one-cycle pulse [hz] times a second: [strobe] with the period in cycles of the
      domain's clock. Raises if the period is less than half a cycle. *)
  val strobe_hz : domain:Domain.t -> hz:float -> Signal.t

  (** Passes [input] on once it has held a single value for [window], by default
      [default_debounce_window]. A change shorter than the window is ignored. A window of
      one cycle or less just generates a single register. *)
  val debounce : ?window:Time_ns.Span.t -> domain:Domain.t -> Signal.t -> Signal.t

  val rising_edge : domain:Domain.t -> Signal.t -> Signal.t
  val falling_edge : domain:Domain.t -> Signal.t -> Signal.t

  (** One cycle high per press of a key: [rising_edge] of [debounce]. *)
  val key_pressed : ?window:Time_ns.Span.t -> domain:Domain.t -> Signal.t -> Signal.t

  (** Goes high the cycle after [input] does, and stays high until [span] after the last
      cycle [input] was high. [span] is [default_pulse_span] by default. A span of one
      cycle or less is a single register. *)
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
