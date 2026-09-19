(* de10_lite/pins.mli *)
open! Base
open Quartzite

(** The DE10-Lite pin table.

    Extracted from Intel's University Program reference project, which ships with Quartus
    at

    {v
      University_Program/Computer_Systems/DE10-Lite/DE10-Lite_Computer/verilog/
        DE10_Lite_Computer.qsf
    v}

    A trimmed copy of that file is committed at [test/reference/de10_lite.qsf], and
    [Test_pins] checks this table against it. Port names are Intel's, lowercased to match
    the Verilog that Hardcaml emits.

    Every pin carries an explicit I/O standard. An unassigned pin defaults to 2.5 V, which
    makes a bank holding 3.3 V pins unfittable. *)

(** The three oscillators, in the order [De10_lite] declares them: [clock_50],
    [clock2_50], and [clock_adc_10] which feeds the on-die ADC only. *)
val clocks : Pin.t list

(** The ten slide switches, [sw0] to [sw9]. *)
val switches : Pin.t list

(** The two pushbuttons. Schmitt-trigger inputs: mechanical contacts. *)
val keys : Pin.t list

(** The ten red LEDs, [ledr0] to [ledr9]. *)
val leds : Pin.t list

(** Six digits, [hex0] to [hex5], eight bits each with segment [7] being the decimal
    point. *)
val seven_segment : Pin.t list

(** The VGA connector: 4 bits per channel through a resistor ladder, plus hsync and
    vsync. *)
val vga : Pin.t list

(** The 64MB ISSI SDRAM. *)
val sdram : Pin.t list

(** The 40-pin header, 36 of which are usable I/O. *)
val gpio : Pin.t list

(** The Arduino Uno R3 shield header: 16 I/O pins and the reset line. *)
val arduino : Pin.t list

(** The ADXL345 accelerometer over SPI. Its two interrupts are numbered from 1. *)
val accelerometer : Pin.t list

(** Every group above, named, in the order they appear in the generated [.qsf]. This is
    the whole board. [De10_lite.Basic.Pins.core] takes the first five, and the rest reach
    a project through the peripheral that uses them. *)
val groups : (string * Pin.t list) list

(** Every pin in [groups], flattened. *)
val all : Pin.t list
