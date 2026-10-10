open! Base
open Hardcaml

(* The MAX 10 on-die ADC (through the altera_modular_adc megafunction).

   TODO: [create] is not implemented, so no design can use the ADC yet.

   A 12-bit successive-approximation converter. The 10M50 has two blocks. The
   DE10-Lite wires out only ADC1. [max_sample_rate_hz] is the total for a block, not per
   channel. *)
let primitive = "altera_modular_adc"
let resolution_bits = 12
let max_sample_rate_hz = 1_000_000

(* The modular ADC requires a dedicated 10 MHz clock. The DE10-Lite supplies it on
   clock_adc_10. *)
let clock_range_hz = 10_000_000, 10_000_000

module Make (P : sig
    val part : Part.t
  end) =
struct
  let primitive = primitive
  let resolution_bits = resolution_bits
  let max_sample_rate_hz = max_sample_rate_hz
  let clock_range_hz = clock_range_hz

  (* Channels in a block. The board decides how many are reachable: the DE10-Lite routes six
     to the Arduino header's analogue pins. *)
  let num_channels = P.part.adc_channels_per_block
  let num_blocks = P.part.adc_blocks
  let channel_bits = Int.ceil_log2 num_channels

  module I = struct
    type 'a t =
      { clock : 'a
      ; clear : 'a
      ; channel : 'a [@bits channel_bits]
      ; start : 'a
      }
    [@@deriving hardcaml]
  end

  module O = struct
    type 'a t =
      { sample : 'a [@bits resolution_bits]
      ; channel : 'a [@bits channel_bits]
      ; valid : 'a
      }
    [@@deriving hardcaml]
  end

  let pins = []

  (* Raises so nothing can depend on a placeholder result. *)
  let create _scope (_ : Signal.t I.t) : Signal.t O.t =
    raise_s
      [%message "[Max10.Adc.create] is not implemented yet" ~part:(P.part.name : string)]
  ;;
end
