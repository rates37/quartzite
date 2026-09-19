(* pll_intf.ml *)
open! Base
open Hardcaml

(** A phase-locked loop, used to derive other clocks from a board oscillator.

    The primitive and the way its parameters are encoded differ by family: altpll on MAX
    10 and Cyclone IV, altera_pll on Cyclone V. A design asks for output frequencies in
    hertz and the device works out how to get there, so nothing about the megafunction's
    parameter names reaches a design. [Pll.Make] is the altpll implementation, which each
    altpll device library applies once.

    [create] returns one [Domain.t] per output, which is what a design should use: it
    carries the output clock, a clear held until [locked] is high, and the frequency the
    output actually runs at. A PLL reaches a ratio of integers and not an arbitrary
    frequency, so that last one is not what was asked for. [Config.error_ppm] says how
    far off it is. *)

module type S = sig
  (** The megafunction to instantiate in the generated RTL. *)
  val primitive : string

  (** The most output clocks this primitive can produce. *)
  val max_outputs : int

  (** Input frequencies the PLL will lock to. Bounds are inclusive. *)
  val input_range_hz : int * int

  (** One requested output clock. *)
  module Output : sig
    type t =
      { frequency_hz : int
      ; phase_degrees : float
      ; duty_cycle_percent : int
      }
    [@@deriving sexp_of, equal]

    (** Defaults: [phase_degrees = 0.], [duty_cycle_percent = 50]. *)
    val create
      :  ?phase_degrees:float
      -> ?duty_cycle_percent:int
      -> frequency_hz:int
      -> unit
      -> t
  end

  (** A solved PLL: the requested outputs, the required counter settings, and the
      frequencies those settings produce. Solving can fail, so [create] below takes
      a [Config.t] and always succeeds.

      One voltage-controlled oscillator feeds every output. It runs at
      [input * multiply_by / divide_by], and each output is that divided again by its own
      post-scale counter. *)
  module Config : sig
    type t [@@deriving sexp_of]

    (** Used when [create] is not given a [tolerance_ppm]. *)
    val default_tolerance_ppm : int

    (** Frequency range of the phase-frequency detector, which is the reference over
        [divide_by]. Inclusive, and the reason [divide_by] is small: a 50 MHz reference
        cannot be divided by more than ten before the detector is out of range. *)
    val pfd_range_hz : int * int

    (** Frequency range of the VCO. Inclusive. Every output is this divided by an integer,
        which is what makes some frequencies unreachable however close the arithmetic
        gets. *)
    val vco_range_hz : int * int

    (** Solves for the counters that get from [input] to every output at once.

        Returns an error: if [outputs] is empty or longer than [max_outputs], if [input]'s
        frequency is outside [input_range_hz], if a duty cycle is not between 1 and 99, or
        if the best counters for an output miss its frequency by more than [tolerance_ppm].

        The megafunction is given a ratio, and solves for them again itself. Solving here
        against the same limits ensures that the two agree: given a ratio no legal counter
        reaches and it silently builds a different frequency. *)
    val create
      :  ?tolerance_ppm:int
      -> input:Clock.t
      -> outputs:Output.t list
      -> unit
      -> t Or_error.t

    val input : t -> Clock.t
    val outputs : t -> Output.t list

    (** The VCO's multiplier and divider shared by every output. *)
    val multiply_by : t -> int

    val divide_by : t -> int

    (** What the VCO runs at. *)
    val vco_hz : t -> float

    (** The post-scale counter of each output in the order asked for. *)
    val post_scale_counters : t -> int list

    (** Multiply and divide factor per output in lowest terms, which is the form the
        megafunction's parameters take. *)
    val factors : t -> (int * int) list

    (** What each output runs at: the VCO over its post-scale counter. A design deriving
        timing from a PLL output wants this rather than the frequency it asked for. *)
    val actual_frequencies_hz : t -> float list

    (** Signed error of each output against what was requested in parts per million. *)
    val error_ppm : t -> float list

    (** Each output as a [Clock.t] carrying the frequency rounded to whole hertz. For
        [Utilities.strobe_hz] and [Clock.cycles_of_span].

        The name is for reading. A derived clock is never a [Sdc.Create_clock]:
        [Sdc.Derive_pll_clocks] declares the outputs of every PLL in the design and names
        them after the instantiation path. *)
    val output_clocks : t -> Clock.t list

    (** The megafunction parameters this config comes to. Exposed so a test can read them
        without building a circuit. *)
    val parameters : t -> Parameter.t list
  end

  (** What you get back from instantiating a PLL. *)
  type t =
    { clocks : Signal.t list (** One clock per requested output in the order asked for. *)
    ; locked : Signal.t
      (** Goes high once the PLL has locked. The output clocks aren't trustworthy before
              it, so a derived domain is held in reset until then. *)
    ; domains : Domain.t list
      (** One domain per output, in the same order: the output clock, its reset
              synchronised off [locked] by [Reset.synchronize], and the frequency the
              output actually runs at from [Config.actual_frequencies_hz]. Time anything
              on a derived clock against this, since the reachable frequency is not the
              requested one. *)
    }

  (** Instantiates the family's PLL, and contributes [Sdc.Derive_pll_clocks] to the
      project so the derived domain is analysed. Without that the timing report says the
      design meets timing because it never looked at the domain.

      [areset] resets the PLL asynchronously and is active high. Tie it low if nothing
      resets it.

      When [scope] is flattening, [Sim.create] runs instead of the megafunction.
      Cyclesim has no model for a vendor primitive, and a design that instantiated one
      unconditionally could not be simulated at all. [Board_sim] creates a flattened
      scope, so a design gets the model in simulation and the megafunction in the
      generated RTL with no branch of its own. *)
  val create
    :  ?instance:string
    -> Scope.t
    -> Config.t
    -> clock:Signal.t
    -> areset:Signal.t
    -> t

  (** The simulation model, for a test that wants it without a flattened scope.

      Cyclesim has one clock, so every output is the reference clock itself: a design that
      divides a clock by two is simulated as though it did not. What the model does
      reproduce is [locked] arriving late, which is the part a design has logic for. *)
  module Sim : sig
    (** Cycles after [areset] falls before [locked] goes high. *)
    val lock_cycles : int

    val create : Config.t -> clock:Signal.t -> areset:Signal.t -> t
  end
end
