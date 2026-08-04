(* pll.ml *)
open! Base
open Hardcaml
open Quartzite

(* MAX 10's PLL, via the altpll megafunction. *)

let primitive = "altpll"
let max_outputs = 5

(* The datasheet gives this per speed grade. What's below is the widest range across all
   of them, so it will accept a clock that some parts would actually reject. Worth
   narrowing per speed grade when [create] gets written. *)
let input_range_hz = 5_000_000, 472_500_000

module Output = struct
  type t =
    { frequency_hz : int
    ; phase_degrees : float
    ; duty_cycle_percent : int
    }
  [@@deriving sexp_of, equal]

  let create ?(phase_degrees = 0.) ?(duty_cycle_percent = 50) ~frequency_hz () =
    { frequency_hz; phase_degrees; duty_cycle_percent }
  ;;
end

type t =
  { clocks : Signal.t list
  ; locked : Signal.t
  }

(* Not implemented yet. Still to do: pick the multiply/divide factors that get to a
   requested frequency, and emit the altpll instantiation with them. Returns an error
   rather than a PLL that looks fine, so nothing depends on it by accident. *)
let create ?instance ~input ~outputs ~areset _inclk =
  ignore (instance : string option);
  ignore (areset : Signal.t);
  Or_error.error_s
    [%message
      "[Max10.Pll.create] is not implemented yet"
        ~(input : Clock.t)
        ~requested:(outputs : Output.t list)]
;;
