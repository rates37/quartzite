(* part.ml *)
open! Base

type t =
  { name : string
  ; ufm_sector_pages : int list
  ; adc_blocks : int
  ; adc_channels_per_block : int
  ; block_ram_blocks : int
  }
[@@deriving sexp_of, compare, equal]

(* TODO: adc_channels_per_block is unconfirmed. Nothing depends on the number until
   [Adc.create] exists, so check it then.

   The rest are sourced: the sector pages come from Quartus' own IP definition (see the
   .mli), the 10M50 has two ADC blocks, of which the DE10-Lite wires out one, and a
   fit report for that part gives the M9K count as 182. *)
let m10m50 =
  { name = "10M50"
  ; ufm_sector_pages = [ 256; 256 ]
  ; adc_blocks = 2
  ; adc_channels_per_block = 16
  ; block_ram_blocks = 182
  }
;;
