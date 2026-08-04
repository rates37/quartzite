(* peripheral.ml *)
open! Base
open Hardcaml

module type S = sig
  module I : Interface.S
  module O : Interface.S

  val prefix : string
  val pin_groups : (string * Pin.t list) list
  val sdc_constraints : string list
end

module None = struct
  module I = Interface.Empty
  module O = Interface.Empty

  let prefix = ""
  let pin_groups = []
  let sdc_constraints = []
end
