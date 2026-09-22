open! Core
open Hardcaml

val free_running_counter
  :  clock:Signal.t
  -> clear:Signal.t
  -> enable:Signal.t
  -> width:int
  -> Signal.t

val strobe : clock:Signal.t -> clear:Signal.t -> cycles:int -> Signal.t

val strobe_hz
  :  clock_spec:Clock.t
  -> clock:Signal.t
  -> clear:Signal.t
  -> hz:float
  -> Signal.t
[@@deprecated "use [With_domain.strobe_hz], which takes the clock and its rate together"]

val default_debounce_window : Time_ns.Span.t
val default_pulse_span : Time_ns.Span.t

val debounce
  :  ?window:Time_ns.Span.t
  -> clock_spec:Clock.t
  -> clock:Signal.t
  -> clear:Signal.t
  -> Signal.t
  -> Signal.t
[@@deprecated "use [With_domain.debounce], which takes the clock and its rate together"]

val rising_edge : clock:Signal.t -> clear:Signal.t -> Signal.t -> Signal.t
val falling_edge : clock:Signal.t -> clear:Signal.t -> Signal.t -> Signal.t

val key_pressed
  :  ?window:Time_ns.Span.t
  -> clock_spec:Clock.t
  -> clock:Signal.t
  -> clear:Signal.t
  -> Signal.t
  -> Signal.t
[@@deprecated
  "use [With_domain.key_pressed], which takes the clock and its rate together"]

val pulse_stretcher
  :  ?span:Time_ns.Span.t
  -> clock_spec:Clock.t
  -> clock:Signal.t
  -> clear:Signal.t
  -> Signal.t
  -> Signal.t
[@@deprecated
  "use [With_domain.pulse_stretcher], which takes the clock and its rate together"]

val pwm : clock:Signal.t -> clear:Signal.t -> bits:int -> duty:Signal.t -> Signal.t

val register_chain
  :  (module Attribute_intf.S)
  -> spec:Reg_spec.t
  -> name:string
  -> stages:int
  -> Signal.t
  -> Signal.t

val synchronizer
  :  ?stages:int
  -> (module Attribute_intf.S)
  -> clock:Signal.t
  -> Signal.t
  -> Signal.t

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

  val synchronizer
    :  ?stages:int
    -> (module Attribute_intf.S)
    -> domain:Domain.t
    -> Signal.t
    -> Signal.t
end
