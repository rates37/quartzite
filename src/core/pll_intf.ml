(* pll_intf.ml *)
open! Base
open Hardcaml

(** A phase-locked loop, used to derive other clocks from a board oscillator.

    TODO: interface only so far. [Max10.Pll.create] returns an error rather than a PLL,
    so nothing can use this yet.

    The primitive and the way its parameters are encoded differ by family: altpll on MAX
    10 and Cyclone IV, altera_pll on Cyclone V. A design just asks for the output
    frequencies it wants and the device works out how to get there. *)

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

  (** What you get back from instantiating a PLL. *)
  type t =
    { clocks : Signal.t list
      (** One clock per requested output, in the order asked for. *)
    ; locked : Signal.t
      (** Goes high once the PLL has locked. Hold the design in reset until then; the
              output clocks aren't trustworthy before it. *)
    }

  (** [create ~input ~outputs ~areset inclk] instantiates the family's PLL.

      Returns an error rather than quietly giving you something close: if [outputs] is
      empty or longer than [max_outputs], if [input]'s frequency is outside
      [input_range_hz], or if a requested output frequency can't be reached from [input]
      with this primitive's dividers. *)
  val create
    :  ?instance:string
    -> input:Clock.t
    -> outputs:Output.t list
    -> areset:Signal.t
    -> Signal.t
    -> t Or_error.t
end
