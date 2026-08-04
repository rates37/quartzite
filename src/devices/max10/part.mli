(* part.mli *)
open! Base

(** The things that vary between MAX 10 parts rather than across the whole family.

    MAX 10 devices share a PLL, a set of synthesis attributes and M9K block RAM. They
    don't share flash geometry or the number of ADC blocks: the 10M08's UFM sectors are a
    different size from the 10M50's. Those live here, and [Device.Make] turns one of these
    into a [Device_intf.S]. *)

type t =
  { name : string
    (** The part number at the start of the ordering code, e.g. "10M50" in
          "10M50DAF484C7G". *)
  ; ufm_sector_pages : int list
    (** User flash sectors in address order, measured in pages, where a page is
          [Ufm.words_per_page] words of [Ufm.data_bits]. This does not include the
          configuration flash sectors, which a design must not touch. *)
  ; adc_blocks : int (** On-die ADC blocks. A board needn't wire all of them out. *)
  ; adc_channels_per_block : int
  }
[@@deriving sexp_of, compare, equal]

(** The part on the DE10-Lite.

    The UFM geometry comes from Quartus' own IP definition in
    altera_onchip_flash_hw_proc.tcl, which gives the 10M50 two UFM sectors of 256 pages
    each. The sector address offsets in the same file (0x800 -> 0x2800 -> 0x4800) work out
    to exactly that, which is a good sign we read it right. *)
val m10m50 : t
