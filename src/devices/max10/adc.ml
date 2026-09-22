open! Base
open Hardcaml

let primitive = "altera_modular_adc"
let resolution_bits = 12
let max_sample_rate_hz = 1_000_000
let clock_range_hz = 10_000_000, 10_000_000

module Make (P : sig
    val part : Part.t
  end) =
struct
  let primitive = primitive
  let resolution_bits = resolution_bits
  let max_sample_rate_hz = max_sample_rate_hz
  let clock_range_hz = clock_range_hz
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

  let create _scope (_ : Signal.t I.t) : Signal.t O.t =
    raise_s
      [%message "[Max10.Adc.create] is not implemented yet" ~part:(P.part.name : string)]
  ;;
end
