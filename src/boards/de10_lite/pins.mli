open! Base
open Quartzite

val clocks : Pin.t list
val switches : Pin.t list
val keys : Pin.t list
val leds : Pin.t list
val seven_segment : Pin.t list
val vga : Pin.t list
val sdram : Pin.t list
val gpio : Pin.t list
val arduino : Pin.t list
val accelerometer : Pin.t list
val groups : (string * Pin.t list) list
val all : Pin.t list
