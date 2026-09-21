(* board_sim.mli *)
open! Core
open Hardcaml

(** Simulates a board.

    [Rtl_generator.Top] gets simulated. Everything between a design and the pins (the
    key inversion, the way a glyph is packed into a display port, the power-on reset)
    only exists in the wrapper, so simulating the design alone would test none of it.

    The interface is [Board_intf.Runtime], so it reads like the board rather than like a
    netlist: press a key, read a display as a character. *)

module Make (B : Board_intf.S) : sig
  include Board_intf.Runtime

  (** Nothing has been clocked yet so the power-on reset is still asserted and the
      switches are down. Reset is not run for you; a test that watches what happens
      during reset needs it that way. Call [release_reset] first otherwise.

      [waves] records a waveform, which costs time and memory, so it's off by default.

      [clock] is what [elapse] converts a span against, and defaults to the board's
      primary clock. Pass a slower one to test a design built against a slower one: at
      50 MHz a second of simulated time is 50 million cycles, which is more than Cyclesim
      can do in a test. The frequency the design was elaborated with and the frequency the
      simulation counts in have to move together, so this is the second half of a design
      taking its clock as a parameter. *)
  val create
    :  ?waves:bool
    -> ?clock:Clock.t
    -> Rtl_generator.Make(B).User_application.create_fn
    -> t

  (** [create] for a design that takes no [Scope.t], the counterpart to
      [Project.main_simple]. *)
  val create_simple
    :  ?waves:bool
    -> ?clock:Clock.t
    -> (Signal.t Rtl_generator.Make(B).User_application.I.t
        -> Signal.t Rtl_generator.Make(B).User_application.O.t)
    -> t

  (** Clocks the design [n] times. A press made with [~bounce] chatters during these
      cycles, since [press] only records what the pin is going to do. Chatter from an
      earlier press that has not finished is dropped by the next [press] or [release] on
      that key. *)
  val cycles : t -> int -> unit

  (** Runs just enough cycles for the power-on reset to finish. *)
  val release_reset : t -> unit

  (** The board drawn as text, sized from the board's own counts:

      {v
        SW    ▼▲▼▲▼▲▼▲▼▲      LEDR  ○●○●○●○●○●
        KEY   [ ] [ ]         HEX   [ ][ ][ ][ ][4][2]
      v}

      Highest index on the left, so this reads the way the board looks and the way you
      write a bit literal. A failing expect test then shows a board rather than a bit
      vector. *)
  val to_ascii : t -> string

  (** [None] unless [create] was passed [~waves:true]. *)
  val waveform : t -> Hardcaml_waveterm_cyclesim.Waveform.t option

  (** Writes the recorded waveform to [file] as a VCD, which GTKWave, ModelSim and
      Surfer all open.

      One cycle is one period of the clock [create] was given, in picoseconds, so a
      cursor reads in the units a scope trace does. The board's clock ports are replaced
      by one clock of that period: Cyclesim clocks the design rather than the port, so
      what it records for a clock port never toggles.

      Raises unless [create] was passed [~waves:true], since nothing was recorded. *)
  val save_vcd : t -> file:string -> unit

  (** Every change this run made to a top-level input, cycle by cycle, as the stimulus a
      {!Vendor_sim} testbench applies. One test description then drives both the cycle
      simulation and a ModelSim run of the same Verilog. *)
  val stimulus : t -> Vendor_sim.Stimulus.t

  (** The raw pin values, for testing the wrapper itself. Everything
      here is as driven, so it is active low wherever the board is. *)
  module Physical : sig
    (** Each of these three raises on a board without the peripheral. *)

    val switches : t -> Bits.t
    val keys : t -> Bits.t
    val leds : t -> Bits.t

    (** [display t i] is the port for digit [i]: 8 bits with the decimal point in bit 7,
        or the 7 segments alone on a board whose digits have no decimal point. *)
    val display : t -> int -> Bits.t

    (** The board's peripheral ports, as the record its [Peripherals] declares. A test
        drives an input by assigning to its ref before [cycles], and reads an output after,
        e.g. [!((peripheral_outputs sim).green_leds.leds)]. *)
    val peripheral_inputs : t -> Bits.t ref B.Peripherals.I.t

    val peripheral_outputs : t -> Bits.t ref B.Peripherals.O.t
  end
end
