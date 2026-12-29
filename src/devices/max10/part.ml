open! Base

type t =
  { name : string
  ; ufm_sector_kilobits : int list
  ; adc_blocks : int
  ; adc_channels_per_block : int
  ; block_ram_blocks : int
  ; logic_elements : int
  ; multiplier_elements : int
  ; plls : int
  ; jtag_idcode : int
  }
[@@deriving sexp_of, compare, equal]

(* [adc_channels_per_block]: Intel's Modular ADC IP (altera_modular_adc_dual_hw.tcl in
   Quartus 18.1) gives a two-ADC die such as the 10M50 channels 0 to 8 on each ADC. Channel
   0 is the dedicated ANAIN pin. Channels 9 to 16 exist only on the one-ADC parts. *)
let m10m50 =
  { name = "10M50"
  ; ufm_sector_kilobits = [ 256; 256 ]
  ; adc_blocks = 2
  ; adc_channels_per_block = 9
  ; block_ram_blocks = 182
  ; logic_elements = 49_760
  ; multiplier_elements = 288
  ; plls = 4
  ; jtag_idcode = 0x031050DD
  }
;;
