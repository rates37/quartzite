open! Core
open Hardcaml

module Make (B : Board_intf.S) : sig
  include Board_intf.Runtime

  val create
    :  ?waves:bool
    -> ?clock:Clock.t
    -> Rtl_generator.Make(B).User_application.create_fn
    -> t

  val create_simple
    :  ?waves:bool
    -> ?clock:Clock.t
    -> (Signal.t Rtl_generator.Make(B).User_application.I.t
        -> Signal.t Rtl_generator.Make(B).User_application.O.t)
    -> t

  val cycles : t -> int -> unit
  val release_reset : t -> unit
  val to_ascii : t -> string
  val waveform : t -> Hardcaml_waveterm_cyclesim.Waveform.t option
  val save_vcd : t -> file:string -> unit
  val stimulus : t -> Vendor_sim.Stimulus.t

  module Physical : sig
    val switches : t -> Bits.t
    val keys : t -> Bits.t
    val leds : t -> Bits.t
    val display : t -> int -> Bits.t
    val peripheral_inputs : t -> Bits.t ref B.Peripherals.I.t
    val peripheral_outputs : t -> Bits.t ref B.Peripherals.O.t
  end
end
