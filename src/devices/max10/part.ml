open! Base

type t =
  { name : string
  ; ufm_sector_pages : int list
  ; adc_blocks : int
  ; adc_channels_per_block : int
  ; block_ram_blocks : int
  ; logic_elements : int
  ; multiplier_elements : int
  ; plls : int
  ; jtag_idcode : int
  }
[@@deriving sexp_of, compare, equal]

(* TODO: [adc_channels_per_block] is unconfirmed. Check it when implementing [Adc.create]. *)
let m10m50 =
  { name = "10M50"
  ; ufm_sector_pages = [ 256; 256 ]
  ; adc_blocks = 2
  ; adc_channels_per_block = 16
  ; block_ram_blocks = 182
  ; logic_elements = 49_760
  ; multiplier_elements = 288
  ; plls = 4
  ; jtag_idcode = 0x031050DD
  }
;;
