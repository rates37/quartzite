open! Base
open Hardcaml

module type S = sig
  module I : Interface.S
  module O : Interface.S

  val pin_groups : (string * Pin.t list) list
  val sdc_constraints : Sdc.t list
end

module None : S
