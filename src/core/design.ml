open! Core
open! Hardcaml

module Make (B : Board_intf.S) = struct
  include B
  module User_application = User_application.Make (B)
  module Rtl_generator = Rtl_generator.Make (B)
  module Constraints = Constraints.Make (B)
  module Project = Project.Make (B)
  module Build_inputs = Build_inputs
  module External_rtl = External_rtl
  module Compile_settings = Compile_settings
  module Memory = Memory.Make (Device)
  module Sim = Board_sim.Make (B)
  module Vendor_sim = Vendor_sim.Make (B)
  module Utilities = Utilities
  module Domain = Domain
  module Message_policy = Message_policy
  module I = User_application.I
  module O = User_application.O

  let primary_domain ?(spec = B.primary_clock) (i : Signal.t I.t) =
    Domain.create ~clock:i.clock ~clear:i.clear ~spec
  ;;

  let empty_output = User_application.empty_output
  let main_simple = Project.main_simple
  let main = Project.main
end
