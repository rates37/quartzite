open! Base

(** What differs between MAX 10 parts.

    Every MAX 10 part has the same PLL, synthesis attributes and M9K block RAM. Flash
    geometry and the ADC block count differ, e.g., the 10M08's UFM sectors are a different
    size from the 10M50's. [Device.Make] turns one of these into a [Device_intf.S]. *)

type t =
  { name : string
    (** The part number at the start of the ordering code, e.g., "10M50" in
        "10M50DAF484C7G". *)
  ; ufm_sector_pages : int list
    (** User flash sectors in address order, in pages of [Ufm.words_per_page] words of
        [Ufm.data_bits]. Excludes the configuration flash sectors, which a design mustn't
        touch. *)
  ; adc_blocks : int (** On-die ADC blocks. *)
  ; adc_channels_per_block : int
    (** Analogue inputs on one ADC block, the dedicated ANAIN pin included. 9 on the 10M50,
        from Intel's Modular ADC IP. ADC1 also has the temperature sensing diode. *)
  ; block_ram_blocks : int
    (** M9K blocks. The 10M50 has 182: the 1,638 Kbit its overview quotes divided by the
        9216 bits of an M9K.

        TODO: other parts' counts come from their overview tables. Check each against
        a fit report's total, since [Memory.check_fits] depends on this number. *)
  ; logic_elements : int
    (** Logic elements, 49,760 on the 10M50. [Device.Make] also uses it as the register
        count, since a MAX 10 logic element has one register. *)
  ; multiplier_elements : int
    (** Embedded 9-bit multiplier elements, 288 on the 10M50: the 144 18x18 multipliers its
        overview quotes. *)
  ; plls : int
  ; jtag_idcode : int
    (** The JTAG IDCODE, as jtagconfig and bin64/pgm_parts.txt give it. *)
  }
[@@deriving sexp_of, compare, equal]

(** The part on the DE10-Lite.

    The UFM geometry comes from Quartus' IP definition in altera_onchip_flash_hw_proc.tcl:
    two UFM sectors of 256 pages each on the 10M50. The sector address offsets in the same
    file (0x800, 0x2800, 0x4800) agree. *)
val m10m50 : t
