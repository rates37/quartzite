open! Base
open Hardcaml

val power_on_cycles : int
val power_on : clock:Signal.t -> Signal.t

val synchronize
  :  ?stages:int
  -> (module Attribute_intf.S)
  -> clock:Signal.t
  -> spec:Clock.t
  -> locked:Signal.t
  -> Domain.t
