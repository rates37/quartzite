(* part.ml *)
open! Base

type t =
  { name : string
  ; ufm_sector_pages : int list
  ; adc_blocks : int
  ; adc_channels_per_block : int
  }
[@@deriving sexp_of, compare, equal]

(* TODO: adc_channels_per_block is unconfirmed. The count varies by device and package,
   and 16 external analogue inputs is what the 10M50 in F484 is believed to have, but it
   hasn't been checked against the MAX 10 Analog to Digital Converter User Guide. Nothing
   depends on the number until [Adc.create] exists, so check it then.

   The other three are sourced: the sector pages come from Quartus' own IP definition (see
   the .mli), and the 10M50 does have two ADC blocks, of which the DE10-Lite wires out
   one. *)
let m10m50 =
  { name = "10M50"
  ; ufm_sector_pages = [ 256; 256 ]
  ; adc_blocks = 2
  ; adc_channels_per_block = 16
  }
;;
