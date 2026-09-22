open! Base

val sanitise_name : string -> string
val check_clocks : (module Board_intf.Basic) -> unit
val check_named_clocks : (module Board_intf.Basic) -> unit
val check_related_clock_groups : (module Board_intf.Basic) -> unit
val check_device : (module Board_intf.Basic) -> unit
val check_counts : (module Board_intf.Basic) -> unit
val check_port_names : (module Board_intf.Basic) -> unit
val check_io_banks : (module Board_intf.Basic) -> pins:Pin.t list -> unit

module Make (B : Board_intf.Basic) :
  Board_intf.S
  with module Device = B.Device
   and module Peripherals = B.Peripherals
   and module Clocks = B.Clocks
   and module Switches = B.Switches
   and module Keys = B.Keys
   and module Leds = B.Leds
