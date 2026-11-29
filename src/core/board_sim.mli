open! Core
open Hardcaml

(** Simulating a whole board

    [Rtl_generator.Top] gets simulated. The interface is [Board_intf.Runtime]. The same test
    can later drive real hardware through that same signature.

    The scope flattens, so a design that instantiates a vendor primitive gets the simulation
    model instead. See [Pll.Sim] and [External_rtl]. *)

module Make (B : Board_intf.S) : sig
  include Board_intf.Runtime

  (** Nothing has been clocked yet, so the power-on reset is still asserted and the switches
      are down. Reset is not released here, so that a test that observes reset behaviour
      reset needs it that way. Call [release_reset] first otherwise.

      [waves] records a waveform (off by default for performance/memory reasons).

      [elapse] converts a span against [clock]. Defaults to the board's primary clock.
      At 50 MHz, 1 second of simulated time = 50 million cycles (way too much for
      cyclesim). The frequency the design was elaborated with and the frequency
      the simulation counts in have to move together.

      Raises if the design's block RAM memories together exceed the part, as emitting the
      project does (see [Memory.check_design_fits]). *)
  val create
    :  ?waves:bool
    -> ?clock:Clock.t
    -> Rtl_generator.Make(B).User_application.create_fn
    -> t

  (** [create] for a design that takes no [Scope.t]. *)
  val create_simple
    :  ?waves:bool
    -> ?clock:Clock.t
    -> (Signal.t Rtl_generator.Make(B).User_application.I.t
        -> Signal.t Rtl_generator.Make(B).User_application.O.t)
    -> t

  (** Clocks the design [n] times. A press made with [~bounce] bounces during these cycles,
      since [press] only records what the pin is going to do. Bounces from an earlier press
      that has not finished is dropped by the next [press] or [release] on that key. *)
  val cycles : t -> int -> unit

  (** Attaches a model of a part wired to the board's peripheral pins, e.g., an SDRAM
      chip or a VGA monitor. [model outputs inputs] reads the design's peripheral outputs
      and drives its peripheral inputs, through the same records as
      [Physical.peripheral_outputs] and [Physical.peripheral_inputs].

      Every model runs once per cycle, before the clock edge, in the order attached. It
      reads the outputs as they were after the previous edge, and the edge then samples
      whatever it drives. On the first cycle, before any edge, the outputs are what the
      registers' power-up values give. A model that copies an output to an input therefore
      adds one cycle. Inputs a model drives are recorded in [stimulus] like any other.

      Models live with the driver they model. This module runs them and contains no
      model of its own. *)
  val attach
    :  t
    -> (Bits.t ref B.Peripherals.O.t -> Bits.t ref B.Peripherals.I.t -> unit)
    -> unit

  (** Runs enough cycles for the power-on reset to finish. *)
  val release_reset : t -> unit

  (** The switches, keys, LEDs and seven-segment displays drawn as text with Unicode
      glyphs.

      {v
        SW    ▼▲▼▲▼▲▼▲▲▲      LEDR  ○●○●○●○●●●
        KEY   [ ] [ ]         HEX   [ ][ ][ ][ ][4][2]
      v}

      Highest index on the left, so this reads the way the board looks in real life. A
      failing expect test then shows a board instead of a bit vector. A display showing
      no recognisable character prints as [?]. *)
  val to_string : t -> string

  (** [None] unless [create] was passed [~waves:true] *)
  val waveform : t -> Hardcaml_waveterm_cyclesim.Waveform.t option

  (** Writes the recorded waveform to [file] as a VCD.

      One cycle is one period of the clock [create] was given, in picoseconds. The board's
      clock ports are replaced by one clock of that period, because Cyclesim clocks the
      design but not the port, so what it records for a clock port never toggles.

      Raises unless [create] was passed [~waves:true] since nothing was recorded. *)
  val save_vcd : t -> file:string -> unit

  (** Every change this run made to a top-level input cycle by cycle. One test description
      can then drive both the cyclesim and a ModelSim run of the same Verilog. *)
  val stimulus : t -> Vendor_sim.Stimulus.t

  (** The raw pin values for testing the wrapper itself. Everything here is as driven, so it
      is active low if the board is. *)
  module Physical : sig
    (** Each of these three raises on a board without the corresponding peripheral. *)

    val switches : t -> Bits.t
    val keys : t -> Bits.t
    val leds : t -> Bits.t

    (** [display t i] is the port for digit [i]: 8 bits with the decimal point in bit 7, or
        the 7 segments alone on a board whose digits have no decimal point. *)
    val display : t -> int -> Bits.t

    (** The board's peripheral ports, as the record its [Peripherals] declares. A test drives
        an input by assigning to its ref before [cycles] and reads an output after. E.g.,
        [!((peripheral_outputs sim).green_leds.leds)]. To drive an input every cycle in
        response to the outputs, use [attach]. *)
    val peripheral_inputs : t -> Bits.t ref B.Peripherals.I.t

    val peripheral_outputs : t -> Bits.t ref B.Peripherals.O.t
  end
end
