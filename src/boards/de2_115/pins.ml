(* de2_115/pins.ml *)

(* The DE2-115 pin table.

   Extracted from Intel's University Program reference project, which ships with Quartus
   at

     University_Program/Computer_Systems/DE2-115/DE2-115_Computer/verilog/
       DE2_115_Computer.qsf

   A trimmed copy of that file is committed at test/reference/de2_115.qsf. Port names
   are Intel's, lowercased to match the Verilog that Hardcaml emits. [Board_tests] checks
   this table against the reference.

   The rest of the board's pins (VGA, SDRAM, SRAM, flash, Ethernet, audio, the LCD, the
   GPIO and HSMC headers) are not transcribed yet. They arrive with the peripherals that
   use them. *)

open! Base
open Quartzite

(** Three 50 MHz clock inputs. *)
let clocks =
  [ Pin.scalar ~port:"clock_50" ~io_standard:Lvttl_3v3 "PIN_Y2"
  ; Pin.scalar ~port:"clock2_50" ~io_standard:Lvttl_3v3 "PIN_AG14"
  ; Pin.scalar ~port:"clock3_50" ~io_standard:Lvttl_3v3 "PIN_AG15"
  ]
;;

let switches =
  Pin.bus
    ~port:"sw"
    ~io_standard:Volts_2v5
    [ "PIN_AB28"
    ; "PIN_AC28"
    ; "PIN_AC27"
    ; "PIN_AD27"
    ; "PIN_AB27"
    ; "PIN_AC26"
    ; "PIN_AD26"
    ; "PIN_AB26"
    ; "PIN_AC25"
    ; "PIN_AB25"
    ; "PIN_AC24"
    ; "PIN_AB24"
    ; "PIN_AB23"
    ; "PIN_AA24"
    ; "PIN_AA23"
    ; "PIN_AA22"
    ; "PIN_Y24"
    ; "PIN_Y23"
    ]
;;

let keys =
  Pin.bus
    ~port:"key"
    ~io_standard:Volts_2v5
    [ "PIN_M23"; "PIN_M21"; "PIN_N21"; "PIN_R24" ]
;;

(** The red LEDs. *)
let leds =
  Pin.bus
    ~port:"ledr"
    ~io_standard:Volts_2v5
    [ "PIN_G19"
    ; "PIN_F19"
    ; "PIN_E19"
    ; "PIN_F21"
    ; "PIN_F18"
    ; "PIN_E18"
    ; "PIN_J19"
    ; "PIN_H19"
    ; "PIN_J17"
    ; "PIN_G17"
    ; "PIN_J15"
    ; "PIN_H16"
    ; "PIN_J16"
    ; "PIN_H17"
    ; "PIN_F15"
    ; "PIN_G15"
    ; "PIN_G16"
    ; "PIN_H15"
    ]
;;

let green_leds =
  Pin.bus
    ~port:"ledg"
    ~io_standard:Volts_2v5
    [ "PIN_E21"
    ; "PIN_E22"
    ; "PIN_E25"
    ; "PIN_E24"
    ; "PIN_H21"
    ; "PIN_G20"
    ; "PIN_G22"
    ; "PIN_G21"
    ; "PIN_F17"
    ]
;;

(** Eight digits of seven segments each. None of them has a decimal point.

    The digits straddle two I/O banks. HEX0 to HEX2 and segments 0 and 1 of HEX3 are in a
    2.5 V bank, and the rest are in a 3.3 V one, so HEX3 is written as two buses. *)
let seven_segment =
  List.concat
    [ Pin.bus
        ~port:"hex0"
        ~io_standard:Volts_2v5
        [ "PIN_G18"; "PIN_F22"; "PIN_E17"; "PIN_L26"; "PIN_L25"; "PIN_J22"; "PIN_H22" ]
    ; Pin.bus
        ~port:"hex1"
        ~io_standard:Volts_2v5
        [ "PIN_M24"; "PIN_Y22"; "PIN_W21"; "PIN_W22"; "PIN_W25"; "PIN_U23"; "PIN_U24" ]
    ; Pin.bus
        ~port:"hex2"
        ~io_standard:Volts_2v5
        [ "PIN_AA25"; "PIN_AA26"; "PIN_Y25"; "PIN_W26"; "PIN_Y26"; "PIN_W27"; "PIN_W28" ]
    ; Pin.bus ~port:"hex3" ~io_standard:Volts_2v5 [ "PIN_V21"; "PIN_U21" ]
    ; Pin.bus
        ~port:"hex3"
        ~io_standard:Lvttl_3v3
        ~first_index:2
        [ "PIN_AB20"; "PIN_AA21"; "PIN_AD24"; "PIN_AF23"; "PIN_Y19" ]
    ; Pin.bus
        ~port:"hex4"
        ~io_standard:Lvttl_3v3
        [ "PIN_AB19"
        ; "PIN_AA19"
        ; "PIN_AG21"
        ; "PIN_AH21"
        ; "PIN_AE19"
        ; "PIN_AF19"
        ; "PIN_AE18"
        ]
    ; Pin.bus
        ~port:"hex5"
        ~io_standard:Lvttl_3v3
        [ "PIN_AD18"
        ; "PIN_AC18"
        ; "PIN_AB18"
        ; "PIN_AH19"
        ; "PIN_AG19"
        ; "PIN_AF18"
        ; "PIN_AH18"
        ]
    ; Pin.bus
        ~port:"hex6"
        ~io_standard:Lvttl_3v3
        [ "PIN_AA17"
        ; "PIN_AB16"
        ; "PIN_AA16"
        ; "PIN_AB17"
        ; "PIN_AB15"
        ; "PIN_AA15"
        ; "PIN_AC17"
        ]
    ; Pin.bus
        ~port:"hex7"
        ~io_standard:Lvttl_3v3
        [ "PIN_AD17"
        ; "PIN_AE17"
        ; "PIN_AG17"
        ; "PIN_AH17"
        ; "PIN_AF17"
        ; "PIN_AG18"
        ; "PIN_AA14"
        ]
    ]
;;

(** Every group, in the order they appear in the generated [.qsf]. *)
let groups =
  [ "clocks", clocks
  ; "switches", switches
  ; "keys", keys
  ; "leds", leds
  ; "green_leds", green_leds
  ; "seven_segment", seven_segment
  ]
;;

let all = List.concat_map groups ~f:snd
