(* design.ml *)
open! Core
open! Hardcaml

(** Everything a design needs for one board, from one functor application.

    {[
      module Board = Design.Make (Quartzite_de10_lite.De10_lite)
      open Board

      let create (i : Signal.t I.t) = { empty_output with leds = i.switches }

      let () = main_simple create
    ]}

    There's no .mli here. Everything below is an alias to a functor application, and
    writing those out again in a signature would seal them, which is the same trap
    that hides peripheral record fields (see [Board_intf]). *)

module Make (B : Board_intf.S) = struct
  (** The board itself: [num_leds], [num_switches], [primary_clock], the polarity flags
      and the pin lists. A design that says [zero num_leds] rather than [zero 10] takes
      its widths from the board, which is the point of the library. *)
  include B

  (** The interface designs are written against: positive logic, widths from the
      board. *)
  module User_application = User_application.Make (B)

  (** Maps that interface onto physical pins, and adds the power-on reset. *)
  module Rtl_generator = Rtl_generator.Make (B)

  (** The .qsf, .sdc and .qpf. *)
  module Constraints = Constraints.Make (B)

  module Project = Project.Make (B)

  (** What a design adds to the Quartus project: an extra source file, a timing
      constraint, a .mif. [Build_inputs.contribute] is how a design or a driver says so
      while it elaborates. *)
  module Build_inputs = Build_inputs

  (** Verilog, VHDL or vendor IP a design did not write: the instantiation and the .qsf
      assignments that put the file in the project, from one declaration. *)
  module External_rtl = External_rtl

  (** Optimisation mode, fitter effort and physical synthesis, as a contribution. What to
      change on a design that misses timing, before sweeping seeds. *)
  module Compile_settings = Compile_settings

  (** Memories that reach the block RAM of the device this board carries, and the capacity
      check for that part. *)
  module Memory = Memory.Make (Device)

  (** Simulates the whole board, pins and everything, etc. *)
  module Sim = Board_sim.Make (B)

  (** A ModelSim testbench and .do script for the generated Verilog, driven by the
      stimulus a [Sim] run recorded. What a cycle simulation cannot model: a PLL's output
      frequency, and an instantiated memory. *)
  module Vendor_sim = Vendor_sim.Make (B)

  (** Helpers that take the clock they run against. [Utilities.With_domain] takes it as
      a [Domain.t], built by [primary_domain] below or handed back by [Pll.create]. *)
  module Utilities = Utilities

  (** A clock, the clear that belongs to it and the frequency it runs at. *)
  module Domain = Domain

  (** What a compile's messages mean for this design: which codes are allowed, which are
      not worth printing, which fail the build whatever Quartus calls them, and the
      severity everything else fails at. [main] combines the board's and the toolchain's
      with the one a design passes it. *)
  module Message_policy = Message_policy

  (** [User_application.I] and [O] under the names a design types. The full names stay
      available for anything that wants to be explicit. *)
  module I = User_application.I

  module O = User_application.O

  (** The board's primary clock domain, taken from a design's own inputs: [i.clock],
      [i.clear] and the board's [primary_clock].

      [spec] overrides the frequency, for a test that builds the design against a slower
      clock and tells [Sim.create] the same one. *)
  let primary_domain ?(spec = B.primary_clock) (i : Signal.t I.t) =
    Domain.create ~clock:i.clock ~clear:i.clear ~spec
  ;;

  (** Every output at its correct width, to override with [{ empty_output with ... }].
      Only the fields a design drives have to be named. *)
  let empty_output = User_application.empty_output

  (** The usual entry point for an example; see [Project.main_simple] and [Project.main]. *)
  let main_simple = Project.main_simple

  let main = Project.main
end
