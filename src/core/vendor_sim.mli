(* vendor_sim.mli *)
open! Core
open Hardcaml

(** A testbench and a ModelSim script for the Verilog a design compiles to.

    Cyclesim models no vendor primitive, so [Pll.create] substitutes [Pll.Sim] and
    [Memory.rom] a registered multiplexer. Both are honest and both mean a cycle
    simulation is not a simulation of what the fitter places: [Pll.Sim] has one clock, so
    a design that divides a clock by two behaves in Cyclesim as though it did not.

    ModelSim-Intel ships with Quartus Prime Lite and models altpll and altsyncram
    properly, because Intel wrote the models. What is missing is the two files that drive
    it, and this generates them: a Verilog testbench that instantiates
    [Rtl_generator.Top], runs every board oscillator at its real frequency and applies a
    stimulus, and a .do script that compiles both and runs the simulation.

    This generates. It does not simulate. [Toolchain.simulate] runs vsim over the script,
    and is optional the way every other Quartus path in the tree is.

    {2 Where the stimulus comes from}

    [Board_sim] records every change a test made to a top-level input, cycle by cycle, and
    [Board_sim.stimulus] hands it over. One test description then produces both
    simulations: the fast approximate one, and the slow accurate one.

    TODO: a design with an altpll in it has been through vsim on both boards. A design
    with an instantiated memory has not, and nothing compares the pins of the two
    simulations against each other. *)

(** What a run drove the top level's inputs with. The clock ports are not here: the
    testbench generates those itself. *)
module Stimulus : sig
  type change =
    { cycle : int (** Cycles of the board's primary clock, counted from 0. *)
    ; port : string (** A port of [Rtl_generator.Top.I], as the board spells it. *)
    ; value : Bits.t
    }
  [@@deriving sexp_of]

  type t =
    { initial : (string * Bits.t) list
      (** Every driven port, as it stood before cycle 0. *)
    ; changes : change list (** In cycle order. A port appears only where it changed. *)
    ; cycles : int (** How many cycles ran, which is where the testbench stops. *)
    }
  [@@deriving sexp_of]

  (** No inputs, no changes and no cycles. A testbench generated from this compiles and
      runs for no time, which is enough to check that the RTL elaborates under ModelSim. *)
  val empty : t
end

(* Everything below is text, so the result signature mentions no type from the board and
   the parameter needs no name. *)
module Make (_ : Board_intf.S) : sig
  (** The same module, so a design that opened [Design.Make] can reach it. *)
  module Stimulus = Stimulus

  (** [project ^ "_tb"], the module the testbench declares and the module vsim loads. *)
  val testbench_name : project:string -> string

  (** The testbench, as Verilog 2001.

      Every board oscillator is a [reg] toggling at half its period on a 1 ns timescale,
      so a design reading two clocks sees the real ratio between them. Each stimulus
      change is applied at a falling edge of the primary clock, which leaves it settled at
      the rising edge the design samples it on, as it is in a cycle simulation. The
      testbench calls $finish after [Stimulus.cycles] cycles. *)
  val testbench : project:string -> Stimulus.t -> string

  (** The .do script: compile the generated top level and the testbench into a fresh work
      library, load the testbench against the family's simulation libraries, write a VCD
      of the board's pins and run to $finish.

      [sources] are extra Verilog files to compile first, for a design that contributed
      RTL of its own. Pass the paths as they sit in the project directory.

      The -L libraries are the precompiled Intel models ModelSim-Intel ships and maps in
      its modelsim.ini, so nothing has to be built before the script runs. Which device
      library that is comes from [Family.simulation_library].

      The design is compiled with vlog +initreg+0. [Reset.power_on] is a counter that
      relies on registers starting at a known value, which an Intel FPGA gives it at
      configuration and a Verilog simulator does not: without the flag the counter starts
      at x, the reset never releases and every output stays x. *)
  val script : ?sources:string list -> project:string -> unit -> string

  (** Writes [project]_tb.v and [project].do into [dir], creating it if it does not exist,
      and returns their names.

      Both land beside the files [Project.emit] wrote and reference the generated top
      level by name, so the script compiles the same Verilog Quartus does. Neither is in
      the {!Manifest}, so [Toolchain.clean ~all:true] leaves them where they are. *)
  val emit
    :  ?sources:string list
    -> dir:string
    -> project:string
    -> Stimulus.t
    -> string list
end
