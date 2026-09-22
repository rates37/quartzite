open! Base
open Hardcaml
open Quartzite

module Green_leds : sig
  val num_leds : int

  module I = Interface.Empty

  module O : sig
    type 'a t = { leds : 'a } [@@deriving sexp_of]

    include Interface.S with type 'a t := 'a t
  end

  val pin_groups : (string * Pin.t list) list
  val sdc_constraints : Sdc.t list
end

module I = Interface.Empty

module O : sig
  type 'a t = { green_leds : 'a Green_leds.O.t } [@@deriving sexp_of]

  include Interface.S with type 'a t := 'a t
end

val pin_groups : (string * Pin.t list) list
val sdc_constraints : Sdc.t list
