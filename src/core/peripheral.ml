open! Base
open Hardcaml

module type S = sig
  module I : Interface.S
  module O : Interface.S

  val pin_groups : (string * Pin.t list) list
  val sdc_constraints : Sdc.t list
  val tristate_ports : Tristate_wrapper.Port.t list
end

module None = struct
  module I = Interface.Empty
  module O = Interface.Empty

  let pin_groups = []
  let sdc_constraints = []
  let tristate_ports = []
end
