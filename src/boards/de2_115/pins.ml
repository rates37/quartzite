open! Base
open Quartzite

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

let gpio =
  Pin.bus
    ~port:"gpio"
    ~io_standard:Lvttl_3v3
    [ "PIN_AB22"
    ; "PIN_AC15"
    ; "PIN_AB21"
    ; "PIN_Y17"
    ; "PIN_AC21"
    ; "PIN_Y16"
    ; "PIN_AD21"
    ; "PIN_AE16"
    ; "PIN_AD15"
    ; "PIN_AE15"
    ; "PIN_AC19"
    ; "PIN_AF16"
    ; "PIN_AD19"
    ; "PIN_AF15"
    ; "PIN_AF24"
    ; "PIN_AE21"
    ; "PIN_AF25"
    ; "PIN_AC22"
    ; "PIN_AE22"
    ; "PIN_AF21"
    ; "PIN_AF22"
    ; "PIN_AD22"
    ; "PIN_AG25"
    ; "PIN_AD25"
    ; "PIN_AH25"
    ; "PIN_AE25"
    ; "PIN_AG22"
    ; "PIN_AE24"
    ; "PIN_AH22"
    ; "PIN_AF26"
    ; "PIN_AE20"
    ; "PIN_AG23"
    ; "PIN_AF20"
    ; "PIN_AH26"
    ; "PIN_AH23"
    ; "PIN_AG26"
    ]
;;

let vga =
  List.concat
    [ Pin.bus
        ~port:"vga_r"
        ~io_standard:Lvttl_3v3
        [ "PIN_E12"
        ; "PIN_E11"
        ; "PIN_D10"
        ; "PIN_F12"
        ; "PIN_G10"
        ; "PIN_J12"
        ; "PIN_H8"
        ; "PIN_H10"
        ]
    ; Pin.bus
        ~port:"vga_g"
        ~io_standard:Lvttl_3v3
        [ "PIN_G8"
        ; "PIN_G11"
        ; "PIN_F8"
        ; "PIN_H12"
        ; "PIN_C8"
        ; "PIN_B8"
        ; "PIN_F10"
        ; "PIN_C9"
        ]
    ; Pin.bus
        ~port:"vga_b"
        ~io_standard:Lvttl_3v3
        [ "PIN_B10"
        ; "PIN_A10"
        ; "PIN_C11"
        ; "PIN_B11"
        ; "PIN_A11"
        ; "PIN_C12"
        ; "PIN_D11"
        ; "PIN_D12"
        ]
    ; [ Pin.scalar ~port:"vga_clk" ~io_standard:Lvttl_3v3 "PIN_A12" ]
    ; [ Pin.scalar ~port:"vga_blank_n" ~io_standard:Lvttl_3v3 "PIN_F11" ]
    ; [ Pin.scalar ~port:"vga_sync_n" ~io_standard:Lvttl_3v3 "PIN_C10" ]
    ; [ Pin.scalar ~port:"vga_hs" ~io_standard:Lvttl_3v3 "PIN_G13" ]
    ; [ Pin.scalar ~port:"vga_vs" ~io_standard:Lvttl_3v3 "PIN_C13" ]
    ]
;;

let sram =
  List.concat
    [ Pin.bus
        ~port:"sram_addr"
        ~io_standard:Lvttl_3v3
        [ "PIN_AB7"
        ; "PIN_AD7"
        ; "PIN_AE7"
        ; "PIN_AC7"
        ; "PIN_AB6"
        ; "PIN_AE6"
        ; "PIN_AB5"
        ; "PIN_AC5"
        ; "PIN_AF5"
        ; "PIN_T7"
        ; "PIN_AF2"
        ; "PIN_AD3"
        ; "PIN_AB4"
        ; "PIN_AC3"
        ; "PIN_AA4"
        ; "PIN_AB11"
        ; "PIN_AC11"
        ; "PIN_AB9"
        ; "PIN_AB8"
        ; "PIN_T8"
        ]
    ; Pin.bus
        ~port:"sram_dq"
        ~io_standard:Lvttl_3v3
        [ "PIN_AH3"
        ; "PIN_AF4"
        ; "PIN_AG4"
        ; "PIN_AH4"
        ; "PIN_AF6"
        ; "PIN_AG6"
        ; "PIN_AH6"
        ; "PIN_AF7"
        ; "PIN_AD1"
        ; "PIN_AD2"
        ; "PIN_AE2"
        ; "PIN_AE1"
        ; "PIN_AE3"
        ; "PIN_AE4"
        ; "PIN_AF3"
        ; "PIN_AG3"
        ]
    ; [ Pin.scalar ~port:"sram_ce_n" ~io_standard:Lvttl_3v3 "PIN_AF8" ]
    ; [ Pin.scalar ~port:"sram_oe_n" ~io_standard:Lvttl_3v3 "PIN_AD5" ]
    ; [ Pin.scalar ~port:"sram_we_n" ~io_standard:Lvttl_3v3 "PIN_AE8" ]
    ; [ Pin.scalar ~port:"sram_ub_n" ~io_standard:Lvttl_3v3 "PIN_AC4" ]
    ; [ Pin.scalar ~port:"sram_lb_n" ~io_standard:Lvttl_3v3 "PIN_AD4" ]
    ]
;;

let sdram =
  List.concat
    [ Pin.bus
        ~port:"dram_addr"
        ~io_standard:Lvttl_3v3
        [ "PIN_R6"
        ; "PIN_V8"
        ; "PIN_U8"
        ; "PIN_P1"
        ; "PIN_V5"
        ; "PIN_W8"
        ; "PIN_W7"
        ; "PIN_AA7"
        ; "PIN_Y5"
        ; "PIN_Y6"
        ; "PIN_R5"
        ; "PIN_AA5"
        ; "PIN_Y7"
        ]
    ; Pin.bus ~port:"dram_ba" ~io_standard:Lvttl_3v3 [ "PIN_U7"; "PIN_R4" ]
    ; [ Pin.scalar ~port:"dram_cas_n" ~io_standard:Lvttl_3v3 "PIN_V7" ]
    ; [ Pin.scalar ~port:"dram_cke" ~io_standard:Lvttl_3v3 "PIN_AA6" ]
    ; [ Pin.scalar ~port:"dram_clk" ~io_standard:Lvttl_3v3 "PIN_AE5" ]
    ; [ Pin.scalar ~port:"dram_cs_n" ~io_standard:Lvttl_3v3 "PIN_T4" ]
    ; Pin.bus
        ~port:"dram_dq"
        ~io_standard:Lvttl_3v3
        [ "PIN_W3"
        ; "PIN_W2"
        ; "PIN_V4"
        ; "PIN_W1"
        ; "PIN_V3"
        ; "PIN_V2"
        ; "PIN_V1"
        ; "PIN_U3"
        ; "PIN_Y3"
        ; "PIN_Y4"
        ; "PIN_AB1"
        ; "PIN_AA3"
        ; "PIN_AB2"
        ; "PIN_AC1"
        ; "PIN_AB3"
        ; "PIN_AC2"
        ; "PIN_M8"
        ; "PIN_L8"
        ; "PIN_P2"
        ; "PIN_N3"
        ; "PIN_N4"
        ; "PIN_M4"
        ; "PIN_M7"
        ; "PIN_L7"
        ; "PIN_U5"
        ; "PIN_R7"
        ; "PIN_R1"
        ; "PIN_R2"
        ; "PIN_R3"
        ; "PIN_T3"
        ; "PIN_U4"
        ; "PIN_U1"
        ]
    ; Pin.bus
        ~port:"dram_dqm"
        ~io_standard:Lvttl_3v3
        [ "PIN_U2"; "PIN_W4"; "PIN_K8"; "PIN_N8" ]
    ; [ Pin.scalar ~port:"dram_ras_n" ~io_standard:Lvttl_3v3 "PIN_U6" ]
    ; [ Pin.scalar ~port:"dram_we_n" ~io_standard:Lvttl_3v3 "PIN_V6" ]
    ]
;;

let groups =
  [ "clocks", clocks
  ; "switches", switches
  ; "keys", keys
  ; "leds", leds
  ; "green_leds", green_leds
  ; "seven_segment", seven_segment
  ; "gpio", gpio
  ; "vga", vga
  ; "sram", sram
  ; "sdram", sdram
  ]
;;

let all = List.concat_map groups ~f:snd
