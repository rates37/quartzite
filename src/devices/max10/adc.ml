(* adc.ml *)
open! Base
open Hardcaml

(* MAX 10's on-die ADC, via the altera_modular_adc megafunction.

   TODO: scaffolding. [create] is not implemented, so no design can use the ADC yet.

   It's a 12-bit successive-approximation converter. The 10M50 has two blocks, and a board
   doesn't have to wire both out; the DE10-Lite only brings out ADC1.

   Watch out for max_sample_rate_hz: it's the total across a block, not per channel. There
   is one converter behind a multiplexer, so sampling six inputs gets you roughly 166 kSPS
   each rather than 1 MSPS each. *)

let primitive = "altera_modular_adc"
let resolution_bits = 12
let max_sample_rate_hz = 1_000_000

(* The modular ADC requires a dedicated 10 MHz clock, which is exactly what the DE10-Lite
   supplies on its clock_adc_10 pin. *)
let clock_range_hz = 10_000_000, 10_000_000

module Make (P : sig
    val part : Part.t
  end) =
struct
  let primitive = primitive
  let resolution_bits = resolution_bits
  let max_sample_rate_hz = max_sample_rate_hz
  let clock_range_hz = clock_range_hz

  (* How many channels the block has. How many you can actually get at depends on the
     board: the DE10-Lite routes six of them to the Arduino header's analogue pins. *)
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

  (* The analogue inputs are dedicated pins, and Intel's reference project gives them no
     location assignment of their own. *)
  let pins = []

  (* Not implemented yet. Raises rather than returning something plausible, so nothing
     can quietly depend on it. *)
  let create _scope (_ : Signal.t I.t) : Signal.t O.t =
    raise_s
      [%message "[Max10.Adc.create] is not implemented yet" ~part:(P.part.name : string)]
  ;;
end
