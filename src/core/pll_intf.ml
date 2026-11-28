open! Base
open Hardcaml

(** A phase-locked loop, used to derive other clocks from a board's oscillator.

    A design requests output frequencies in hertz. The device's implementation handles
    the megafunction and its parameter names. [Pll.Make] implements this for altpll
    which is used by MAX 10 and Cyclone IV.

    Use the [Domain.t] that [create] returns for each output. It contains the output
    clock, a clear held until [locked] goes high, and the frequency the output runs at. A
    PLL can only reach integer ratios of its input, so that frequency may differ from the
    one requested. [Config.error_ppm] gives the difference. *)

module type S = sig
  (** The megafunction instantiated in the generated RTL. *)
  val primitive : string

  (** The maximum number of output clocks. *)
  val max_outputs : int

  (** The input frequencies the PLL can lock to (inclusive). *)
  val input_range_hz : int * int

  (** One requested output clock. *)
  module Output : sig
    type t =
      { frequency_hz : int
      ; phase_degrees : float
      ; duty_cycle_percent : int
      }
    [@@deriving sexp_of, equal]

    (** [phase_degrees] defaults to 0 and [duty_cycle_percent] to 50. *)
    val create
      :  ?phase_degrees:float
      -> ?duty_cycle_percent:int
      -> frequency_hz:int
      -> unit
      -> t
  end

  (** A solved PLL: the requested outputs, the counter settings, and the frequencies those
      settings produce. Solving can fail here, but [create] below cannot fail.

      One VCO feeds every output. It runs at [input * multiply_by / divide_by], and each
      output divides that again by its own post-scale counter. *)
  module Config : sig
    type t [@@deriving sexp_of]

    (** The tolerance used when [create] is not given a [tolerance_ppm] value. *)
    val default_tolerance_ppm : int

    (** The frequency range of the phase-frequency detector, which runs at the input over
        [divide_by]. Inclusive. *)
    val pfd_range_hz : int * int

    (** The frequency range of the VCO (inclusive). Every output is the VCO frequency
        divided by an integer, so some output frequencies cannot be reached perfectly. *)
    val vco_range_hz : int * int

    (** Solves for counters that produce every output from [input].

        Returns an error: if [outputs] is empty or longer than [max_outputs], if [input] is
        outside [input_range_hz], if a duty cycle is outside 1 to 99, or if the closest
        counters miss an output's frequency by more than [tolerance_ppm].

        The megafunction receives a ratio and solves for its own counters. Given a ratio no
        legal counters can reach, it builds a different frequency without an error. *)
    val create
      :  ?tolerance_ppm:int
      -> input:Clock.t
      -> outputs:Output.t list
      -> unit
      -> t Or_error.t

    val input : t -> Clock.t
    val outputs : t -> Output.t list

    (** The VCO multiplier shared by every output. *)
    val multiply_by : t -> int

    (** The VCO divider shared by every output. *)
    val divide_by : t -> int

    (** The VCO frequency. *)
    val vco_hz : t -> float

    (** The post-scale counter of each output in the order requested. *)
    val post_scale_counters : t -> int list

    (** The multiply and divide factors of each output in lowest terms. The
        megafunction's parameters take this form. *)
    val factors : t -> (int * int) list

    (** The frequency of each output: the VCO frequency over its post-scale counter.
        Derive timing on a PLL output from this, not from the requested frequency. *)
    val actual_frequencies_hz : t -> float list

    (** The signed error of each output against its requested frequency in parts per
        million. *)
    val error_ppm : t -> float list

    (** Each output as a [Clock.t] with its frequency rounded to whole hertz for
        [Utilities.With_domain.strobe_hz] and [Clock.cycles_of_span].

        The clock name is only a label. A PLL output never gets an [Sdc.Create_clock].
        [Sdc.Derive_pll_clocks] declares every PLL output in the design and names each
        after its instance path. *)
    val output_clocks : t -> Clock.t list

    (** The megafunction parameters for this config. Exposed so a test can check them
        without making a circuit. *)
    val parameters : t -> Parameter.t list
  end

  (** An instantiated PLL. *)
  type t =
    { clocks : Signal.t list (** One clock per requested output in the order requested. *)
    ; locked : Signal.t
      (** High once the PLL has locked. The output clocks are unreliable before then, so
          each derived domain is held in reset until it goes high. *)
    ; domains : Domain.t list
      (** One domain per output, in the same order. Each contains the output clock, a
          clear synchronised from [locked] by [Reset.synchronize], and the frequency from
          [Config.actual_frequencies_hz]. *)
    }

  (** Instantiates the family's PLL. Also adds [Sdc.Derive_pll_clocks] to the project's
      constraints. Without it, timing analysis skips the derived domains and the report
      may show the design meeting timing requirements even if it doesn't.

      [areset] is an active-high asynchronous reset for the PLL. Tie low if unused.

      Cyclesim has no model for a vendor primitive. When [scope] flattens the design,
      [create] builds [Sim.create] in place of the megafunction. [Board_sim] creates a
      flattened scope, so the same design code gets the model in simulation and the
      megafunction in the generated RTL. *)
  val create
    :  ?instance:string
    -> Scope.t
    -> Config.t
    -> clock:Signal.t
    -> areset:Signal.t
    -> t

  (** The simulation model. For a test that needs it without a flattened scope.

      Cyclesim has a single clock, so every output is the single input clock. A design
      that halves its clock simulates as though it did not. The model does reproduce the
      delay before [locked] goes high. *)
  module Sim : sig
    (** The number of cycles after [areset] falls before [locked] goes high. *)
    val lock_cycles : int

    val create : Config.t -> clock:Signal.t -> areset:Signal.t -> t
  end
end
