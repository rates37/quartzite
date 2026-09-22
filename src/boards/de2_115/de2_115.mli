open! Base
open Quartzite

val name : string
val sanitised_name : string
val device : string

module Device = Quartzite_cyclone4.Device_ep4ce115

val clocks : Clock.t list
val primary_clock : Clock.t

module Clocks = Clocks

val clk1 : Clock.t
val clk2 : Clock.t
val clk3 : Clock.t
val related_clock_groups : Clock.t list list

module Switches : Hardcaml.Interface.S with type 'a t = 'a
module Keys : Hardcaml.Interface.S with type 'a t = 'a
module Leds : Hardcaml.Interface.S with type 'a t = 'a

val num_switches : int
val num_keys : int
val num_leds : int
val num_seven_segment : int
val seven_segment_decimal_point : bool
val keys_active_low : bool
val seven_segment_active_low : bool
val seven_segment_port : string
val sdc_constraints : Sdc.t list

module Pins : sig
  val core : Pin.t list
  val all : Pin.t list
  val groups : (string * Pin.t list) list
end

module Peripherals = Peripherals

val global_assignments : (string * string) list
val raw_qsf_lines : string list
val message_policy : Message_policy.t
