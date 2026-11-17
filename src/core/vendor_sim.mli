open! Core
open Hardcaml

(** A testbench and ModelSim script for the Verilog a design compiles to.

    Cyclesim models can't model Quartus vendor primitives, so [Pll.create] substitutes with
    [Pll.Sim] and [Memory.rom] with a registered multiplexer. Both mean a cyclesim simulation
    is not guaranteed simulation of what the fitter places.

    ModelSim-Intel comes as part of Quartus Prime Lite and models altpll and altsyncram 
    truthfully (or at least as per the IP author). But it's missing the two files that drive
    it, so this generates them: a Verilog testbench that instantiates [Rtl_generator.Top], 
    runs every board oscillator at its real frequency and applies a stimulus, and a .do script
    that compiles both and runs the simulation.

    This generates and does not simulate. [Toolchain.simulate] runs vsim over the script, and
    is optional.

    {2 Where the stimulus comes from}

    [Board_sim] records every change a test made to a top-level input, cycle by cycle. One
    test description then produces both simulations (the fast approximate one and the slow
    accurate one).

    A design with an altpll has been through vsim on both boards. On the DE10-Lite, a
    [Memory.rom] read back its .mif through altsyncram, and its LED pins matched the
    Cyclesim run at every clock edge, as did a design with no vendor primitive. No test can
    run that comparison since it needs ModelSim. *)

(** What a run drove the top level inputs with. The clock ports are not here as the
    testbench generates them itself *)
module Stimulus : sig
  type change =
    { cycle : int (** Cycles of the board's primary clock, counted from 0. *)
    ; port : string (** A port of [Rtl_generator.Top.I], as the board spells it. *)
    ; value : Bits.t
    }
  [@@deriving sexp_of]

  type t =
    { initial : (string * Bits.t) list
      (** Every driven port in the state before cycle 0. *)
    ; changes : change list (** In cycle order. A port appears only where it changed. *)
    ; cycles : int (** How many cycles ran. *)
    }
  [@@deriving sexp_of]

  (** No inputs, no changes, and no cycles. A testbench generated from this compiles and runs
      for 0 time. *)
  val empty : t
end

module Make (_ : Board_intf.S) : sig
  (** So a design that opened [Design.Make] can reach it. *)
  module Stimulus = Stimulus

  (** [project ^ "_tb"], the module the testbench declares and the one vsim loads. *)
  val testbench_name : project:string -> string

  (** The testbench in Verilog 2001.

      Every board oscillator is a [reg] toggling at half its period on a 1 ns timescale. A
      design reading two clocks sees the real ratio between them. Each stimulus change is
      applied at a falling edge of the primary clock, which leaves it settled at the rising
      edge the design samples it on, as in a cycle simulation. The testbench calls $finish
      after [Stimulus.cycles] cycles. *)
  val testbench : project:string -> Stimulus.t -> string

  (** The .do script: compile the generated top level and the testbench into a fresh work
      library -> load the testbench against the family's simulation libraries -> write a
      VCD of the board's pins and run to $finish.

      [sources] are extra Verilog files to compile first, e.g. for a design that contributed
      RTL of its own. Pass the paths as they sit in the project directory.

      The -L libraries are the precompiled Intel models ModelSim-Intel ships and maps in its
      modelsim.ini, so nothing has to be built before the script runs. altpll and altsyncram
      come from altera_mf_ver, and the device primitives they expand into, from
      [Family.simulation_library].

      The design is compiled with vlog +initreg+0. [Reset.power_on] is a counter that relies
      on registers starting at a known value. Without the flag the counter starts at x, the
      reset never releases and every output stays x.

      The VCD covers the board's pins, i.e., same as what a cycle simulation's VCD holds. The
      script has a commented line for the design's own signals as well, left commented
      because it also records the internals of every vendor model: e.g., one altpll is around
      3000 signals and produced a needlessly large VCD of a few hundred megabytes. *)
  val script : ?sources:string list -> project:string -> unit -> string

  (** Writes PROJECT_tb.v and PROJECT.do into [dir] creating it if needed, and returns their
      names.

      Both land beside the files [Project.emit] wrote and refer to the generated top level by
      name, so the script compiles the same Verilog that Quartus does. Neither is in the
      [Manifest], so [Toolchain.clean ~all:true] will not modify them. *)
  val emit
    :  ?sources:string list
    -> dir:string
    -> project:string
    -> Stimulus.t
    -> string list
end
