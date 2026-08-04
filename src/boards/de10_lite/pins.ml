(* de10_lite/pins.ml *)

(* The DE10-Lite pin table.

   Extracted from Intel's University Program reference project, which ships with Quartus
   at

     University_Program/Computer_Systems/DE10-Lite/DE10-Lite_Computer/verilog/
       DE10_Lite_Computer.qsf

   A trimmed copy of that file is committed at test/reference/de10_lite.qsf. Port names
   are Intel's, lowercased to match the Verilog that Hardcaml emits.

   [Test_pins] checks this table against the reference. *)

open! Base
open Quartzite

(** The three oscillators. [clock_adc_10] feeds the on-die ADC only. *)
let clocks =
  [ Pin.scalar ~port:"clock_50" ~io_standard:Lvttl_3v3 "PIN_P11"
  ; Pin.scalar ~port:"clock2_50" ~io_standard:Lvttl_3v3 "PIN_N14"
  ; Pin.scalar ~port:"clock_adc_10" ~io_standard:Lvttl_3v3 "PIN_N5"
  ]
;;

let switches =
  Pin.bus
    ~port:"sw"
    ~io_standard:Lvttl_3v3
    [ "PIN_C10"
    ; "PIN_C11"
    ; "PIN_D12"
    ; "PIN_C12"
    ; "PIN_A12"
    ; "PIN_B12"
    ; "PIN_A13"
    ; "PIN_A14"
    ; "PIN_B14"
    ; "PIN_F15"
    ]
;;

(** Schmitt-trigger inputs: these are mechanical contacts. *)
let keys = Pin.bus ~port:"key" ~io_standard:Schmitt_trigger_3v3 [ "PIN_B8"; "PIN_A7" ]

let leds =
  Pin.bus
    ~port:"ledr"
    ~io_standard:Lvttl_3v3
    [ "PIN_A8"
    ; "PIN_A9"
    ; "PIN_A10"
    ; "PIN_B10"
    ; "PIN_D13"
    ; "PIN_C13"
    ; "PIN_E14"
    ; "PIN_D14"
    ; "PIN_A11"
    ; "PIN_B11"
    ]
;;

(** Six digits, segment [7] being the decimal point. *)
let seven_segment =
  List.concat
    [ Pin.bus
        ~port:"hex0"
        ~io_standard:Lvttl_3v3
        [ "PIN_C14"
        ; "PIN_E15"
        ; "PIN_C15"
        ; "PIN_C16"
        ; "PIN_E16"
        ; "PIN_D17"
        ; "PIN_C17"
        ; "PIN_D15"
        ]
    ; Pin.bus
        ~port:"hex1"
        ~io_standard:Lvttl_3v3
        [ "PIN_C18"
        ; "PIN_D18"
        ; "PIN_E18"
        ; "PIN_B16"
        ; "PIN_A17"
        ; "PIN_A18"
        ; "PIN_B17"
        ; "PIN_A16"
        ]
    ; Pin.bus
        ~port:"hex2"
        ~io_standard:Lvttl_3v3
        [ "PIN_B20"
        ; "PIN_A20"
        ; "PIN_B19"
        ; "PIN_A21"
        ; "PIN_B21"
        ; "PIN_C22"
        ; "PIN_B22"
        ; "PIN_A19"
        ]
    ; Pin.bus
        ~port:"hex3"
        ~io_standard:Lvttl_3v3
        [ "PIN_F21"
        ; "PIN_E22"
        ; "PIN_E21"
        ; "PIN_C19"
        ; "PIN_C20"
        ; "PIN_D19"
        ; "PIN_E17"
        ; "PIN_D22"
        ]
    ; Pin.bus
        ~port:"hex4"
        ~io_standard:Lvttl_3v3
        [ "PIN_F18"
        ; "PIN_E20"
        ; "PIN_E19"
        ; "PIN_J18"
        ; "PIN_H19"
        ; "PIN_F19"
        ; "PIN_F20"
        ; "PIN_F17"
        ]
    ; Pin.bus
        ~port:"hex5"
        ~io_standard:Lvttl_3v3
        [ "PIN_J20"
        ; "PIN_K20"
        ; "PIN_L18"
        ; "PIN_N18"
        ; "PIN_M20"
        ; "PIN_N19"
        ; "PIN_N20"
        ; "PIN_L19"
        ]
    ]
;;

(** 4 bits per channel through a resistor ladder. *)
let vga =
  List.concat
    [ Pin.bus
        ~port:"vga_r"
        ~io_standard:Lvttl_3v3
        [ "PIN_AA1"; "PIN_V1"; "PIN_Y2"; "PIN_Y1" ]
    ; Pin.bus
        ~port:"vga_g"
        ~io_standard:Lvttl_3v3
        [ "PIN_W1"; "PIN_T2"; "PIN_R2"; "PIN_R1" ]
    ; Pin.bus
        ~port:"vga_b"
        ~io_standard:Lvttl_3v3
        [ "PIN_P1"; "PIN_T1"; "PIN_P4"; "PIN_N2" ]
    ; [ Pin.scalar ~port:"vga_hs" ~io_standard:Lvttl_3v3 "PIN_N3" ]
    ; [ Pin.scalar ~port:"vga_vs" ~io_standard:Lvttl_3v3 "PIN_N1" ]
    ]
;;

(** 64MB ISSI SDRAM. *)
let sdram =
  List.concat
    [ Pin.bus
        ~port:"dram_addr"
        ~io_standard:Lvttl_3v3
        [ "PIN_U17"
        ; "PIN_W19"
        ; "PIN_V18"
        ; "PIN_U18"
        ; "PIN_U19"
        ; "PIN_T18"
        ; "PIN_T19"
        ; "PIN_R18"
        ; "PIN_P18"
        ; "PIN_P19"
        ; "PIN_T20"
        ; "PIN_P20"
        ; "PIN_R20"
        ]
    ; Pin.bus ~port:"dram_ba" ~io_standard:Lvttl_3v3 [ "PIN_T21"; "PIN_T22" ]
    ; [ Pin.scalar ~port:"dram_cas_n" ~io_standard:Lvttl_3v3 "PIN_U21" ]
    ; [ Pin.scalar ~port:"dram_cke" ~io_standard:Lvttl_3v3 "PIN_N22" ]
    ; [ Pin.scalar ~port:"dram_clk" ~io_standard:Lvttl_3v3 "PIN_L14" ]
    ; [ Pin.scalar ~port:"dram_cs_n" ~io_standard:Lvttl_3v3 "PIN_U20" ]
    ; Pin.bus
        ~port:"dram_dq"
        ~io_standard:Lvttl_3v3
        [ "PIN_Y21"
        ; "PIN_Y20"
        ; "PIN_AA22"
        ; "PIN_AA21"
        ; "PIN_Y22"
        ; "PIN_W22"
        ; "PIN_W20"
        ; "PIN_V21"
        ; "PIN_P21"
        ; "PIN_J22"
        ; "PIN_H21"
        ; "PIN_H22"
        ; "PIN_G22"
        ; "PIN_G20"
        ; "PIN_G19"
        ; "PIN_F22"
        ]
    ; [ Pin.scalar ~port:"dram_ldqm" ~io_standard:Lvttl_3v3 "PIN_V22" ]
    ; [ Pin.scalar ~port:"dram_ras_n" ~io_standard:Lvttl_3v3 "PIN_U22" ]
    ; [ Pin.scalar ~port:"dram_udqm" ~io_standard:Lvttl_3v3 "PIN_J21" ]
    ; [ Pin.scalar ~port:"dram_we_n" ~io_standard:Lvttl_3v3 "PIN_V20" ]
    ]
;;

(** The 40-pin header, 36 of which are usable I/O. *)
let gpio =
  Pin.bus
    ~port:"gpio"
    ~io_standard:Lvttl_3v3
    [ "PIN_V10"
    ; "PIN_W10"
    ; "PIN_V9"
    ; "PIN_W9"
    ; "PIN_V8"
    ; "PIN_W8"
    ; "PIN_V7"
    ; "PIN_W7"
    ; "PIN_W6"
    ; "PIN_V5"
    ; "PIN_W5"
    ; "PIN_AA15"
    ; "PIN_AA14"
    ; "PIN_W13"
    ; "PIN_W12"
    ; "PIN_AB13"
    ; "PIN_AB12"
    ; "PIN_Y11"
    ; "PIN_AB11"
    ; "PIN_W11"
    ; "PIN_AB10"
    ; "PIN_AA10"
    ; "PIN_AA9"
    ; "PIN_Y8"
    ; "PIN_AA8"
    ; "PIN_Y7"
    ; "PIN_AA7"
    ; "PIN_Y6"
    ; "PIN_AA6"
    ; "PIN_Y5"
    ; "PIN_AA5"
    ; "PIN_Y4"
    ; "PIN_AB3"
    ; "PIN_Y3"
    ; "PIN_AB2"
    ; "PIN_AA2"
    ]
;;

(** Arduino Uno R3 shield header. *)
let arduino =
  List.concat
    [ Pin.bus
        ~port:"arduino_io"
        ~io_standard:Lvttl_3v3
        [ "PIN_AB5"
        ; "PIN_AB6"
        ; "PIN_AB7"
        ; "PIN_AB8"
        ; "PIN_AB9"
        ; "PIN_Y10"
        ; "PIN_AA11"
        ; "PIN_AA12"
        ; "PIN_AB17"
        ; "PIN_AA17"
        ; "PIN_AB19"
        ; "PIN_AA19"
        ; "PIN_Y19"
        ; "PIN_AB20"
        ; "PIN_AB21"
        ; "PIN_AA20"
        ]
    ; [ Pin.scalar ~port:"arduino_reset_n" ~io_standard:Lvttl_3v3 "PIN_F16" ]
    ]
;;

(** ADXL345 over SPI. Its two interrupts are numbered from 1. *)
let accelerometer =
  List.concat
    [ [ Pin.scalar ~port:"g_sensor_cs_n" ~io_standard:Lvttl_3v3 "PIN_AB16" ]
    ; Pin.bus
        ~port:"g_sensor_int"
        ~io_standard:Lvttl_3v3
        ~first_index:1
        [ "PIN_Y14"; "PIN_Y13" ]
    ; [ Pin.scalar ~port:"g_sensor_sclk" ~io_standard:Lvttl_3v3 "PIN_AB15" ]
    ; [ Pin.scalar ~port:"g_sensor_sdi" ~io_standard:Lvttl_3v3 "PIN_V11" ]
    ; [ Pin.scalar ~port:"g_sensor_sdo" ~io_standard:Lvttl_3v3 "PIN_V12" ]
    ]
;;

(** Every group, in the order they appear in the generated [.qsf]. *)
let groups =
  [ "clocks", clocks
  ; "switches", switches
  ; "keys", keys
  ; "leds", leds
  ; "seven_segment", seven_segment
  ; "vga", vga
  ; "sdram", sdram
  ; "gpio", gpio
  ; "arduino", arduino
  ; "accelerometer", accelerometer
  ]
;;

let all = List.concat_map groups ~f:snd
