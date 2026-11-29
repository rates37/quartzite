open! Core
open! Hardcaml

(** One functor application for everything a design needs on a board

    {[
      module Board = Design.Make (Quartzite_de10_lite.De10_lite)
      open Board

      let create (i : Signal.t I.t) = { empty_output with leds = i.switches }
      let () = main_simple create
    ]}

    This file has no .mli. Every item is an alias to a functor application and a
    signature would seal them. A sealed alias hides peripheral record fields. *)
module Make (B : Board_intf.S) = struct
  (** The board: [num_leds], [num_switches], [primary_clock], the polarity flags and the pin
      lists. *)
  include B

  (** The interface a design is written against, in positive logic with widths from the
      board. *)
  module User_application = User_application.Make (B)

  (** Maps that interface onto physical pins and adds the power-on reset. *)
  module Rtl_generator = Rtl_generator.Make (B)

  (** The .qsf, .sdc and .qpf. *)
  module Constraints = Constraints.Make (B)

  module Project = Project.Make (B)

  (** Additions to the Quartus project, e.g., a source file, a timing constraint or .mif.
      A design or driver adds them with [Build_inputs.contribute] during elaboration. *)
  module Build_inputs = Build_inputs

  (** Verilog, VHDL or vendor IP from outside the design. One declaration gives the
      instantiation and the .qsf assignments that add the file to the project. *)
  module External_rtl = External_rtl

  (** Optimisation mode, fitter effort and physical synthesis. *)
  module Compile_settings = Compile_settings

  (** Memories mapped to the BRAM of this board's device, and the capacity check for
      that part. *)
  module Memory = Memory.Make (Device)

  (** Simulation of the whole board. *)
  module Sim = Board_sim.Make (B)

  (** The running board (as the same [Board_intf.Runtime] as [Sim]) for
      hardware-in-the-loop tests of a HIL build. *)
  module Hardware = Board_hardware.Make (B)

  (** What a HIL build adds: the register map [Hardware] uses. *)
  module Hil = Hil.Make (B)

  (** A ModelSim testbench and .do script for the generated Verilog, driven by the stimulus
      from a [Sim] run. Use it for a PLL output frequency or an instantiated memory, which
      a cycle simulation can not model. *)
  module Vendor_sim = Vendor_sim.Make (B)

  (** Helpers that take the clock they run in. [Utilities.With_domain] takes it as a
      [Domain.t] from either [primary_domain] or [Pll.create]. *)
  module Utilities = Utilities

  (** Avalon-MM and Avalon-ST interfaces, the register file slave, and the simulation
      master. *)
  module Avalon = Avalon

  (** Host access over JTAG. [On_board] is [Hardware] with this board's family and device
      filled in. *)
  module Jtag_master = struct
    include Jtag_master

    module On_board (Bus : Avalon.Mm) = struct
      module Hardware = Hardware (Bus)

      let create ?instance scope domain ~slave =
        Hardware.create
          ?instance
          scope
          ~family:Device.family
          ~device:B.device
          domain
          ~slave
      ;;
    end
  end

  (** A console over JTAG. [create] has this board's family and device filled in. *)
  module Jtag_uart = struct
    include Jtag_uart

    let create ?instance ?drop_after scope domain ~tx =
      create ?instance ?drop_after scope ~family:Device.family ~device:B.device domain ~tx
    ;;
  end

  (** A clock + clear and frequency. *)
  module Domain = Domain

  (** The rules for a compile's messages: allowed codes, codes not printed, codes that
      always fail the build, and the severity at which any other message fails. [main]
      combines the board's policy, the toolchain's policy and the design's policy. *)
  module Message_policy = Message_policy

  (** [User_application.I] and [O] with shorter names *)
  module I = User_application.I

  module O = User_application.O

  (** The board's primary clock domain from [i.clock], [i.clear] and [primary_clock].

      [spec] overrides the frequency. A test uses it to build design against a slower
      clock and passes the same clock to [Sim.create]. *)
  let primary_domain ?(spec = B.primary_clock) (i : Signal.t I.t) =
    Domain.create ~clock:i.clock ~clear:i.clear ~spec
  ;;

  (** Every output, driven to zero. Override the fields a design drives with
      [{ empty_output with ... }]. *)
  let empty_output = User_application.empty_output

  (** Hardcaml's resource estimate for a design. See [Rtl_generator.utilization]. *)
  let utilization = Rtl_generator.utilization

  (** The entry points for an executable. See [Project.main_simple] and [Project.main]. *)
  let main_simple = Project.main_simple

  let main = Project.main
end
