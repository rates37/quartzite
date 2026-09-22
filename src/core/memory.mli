open! Base
open Hardcaml

module Make (_ : Device_intf.S) : sig
  val block_ram_bits : int
  val blocks_used : width:int -> depth:int -> int
  val check_fits : width:int -> depth:int -> unit Or_error.t

  val single_port
    :  ?style:[ `Block | `Logic ]
    -> ?name:string
    -> ?collision_mode:Ram.Collision_mode.t
    -> clock:Signal.t
    -> address:Signal.t
    -> write_enable:Signal.t
    -> write_data:Signal.t
    -> depth:int
    -> unit
    -> Signal.t

  val simple_dual_port
    :  ?style:[ `Block | `Logic ]
    -> ?name:string
    -> ?collision_mode:Ram.Collision_mode.t
    -> ?read_clock:Signal.t
    -> ?read_enable:Signal.t
    -> clock:Signal.t
    -> write_enable:Signal.t
    -> write_address:Signal.t
    -> write_data:Signal.t
    -> read_address:Signal.t
    -> depth:int
    -> unit
    -> Signal.t

  val rom
    :  ?name:string
    -> Scope.t
    -> contents:Bits.t array
    -> clock:Signal.t
    -> address:Signal.t
    -> Signal.t

  val mif_of_contents : Bits.t array -> string
end
