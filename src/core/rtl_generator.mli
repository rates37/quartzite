open! Base
open Hardcaml

module Make (B : Board_intf.S) : sig
  module User_application : module type of User_application.Make (B)

  val top_name : string
  val display_bits : int
  val power_on_reset_cycles : int

  module Top : sig
    module I : sig
      type 'a t =
        { clocks : 'a list
        ; switches : 'a B.Switches.t
        ; keys : 'a B.Keys.t
        ; peripherals : 'a B.Peripherals.I.t
        }
      [@@deriving sexp_of]

      include Interface.S with type 'a t := 'a t
    end

    module O : sig
      type 'a t =
        { leds : 'a B.Leds.t
        ; seven_segment : 'a list
        ; peripherals : 'a B.Peripherals.O.t
        }
      [@@deriving sexp_of]

      include Interface.S with type 'a t := 'a t
    end
  end

  val create
    :  User_application.create_fn
    -> Scope.t
    -> Signal.t Top.I.t
    -> Signal.t Top.O.t

  val circuit : User_application.create_fn -> Circuit.t * Scope.t * Build_inputs.t
  val generate : User_application.create_fn -> Rtl.Output_mode.t -> Build_inputs.t
end
