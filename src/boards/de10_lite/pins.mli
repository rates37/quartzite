open! Base
open Quartzite

(** The DE10-Lite pin table.

    Extracted from Intel's University Program reference project, which comes with Quartus
    at a path like:

    {v
      University_Program/Computer_Systems/DE10-Lite/DE10-Lite_Computer/verilog/
        DE10_Lite_Computer.qsf
    v}

    A trimmed copy is at [test/reference/de10_lite.qsf], and [Test_pins] checks this table
    against it. Port names are Intel's, but lowercased to match the Verilog Hardcaml emits.

    Every pin has an explicit I/O standard. Quartus gives an unassigned pin 2.5 V, and a
    2.5 V pin in a bank of 3.3 V pins cannot be fitted. *)

(** The three oscillators in the order [De10_lite] declares them: [clock_50], [clock2_50],
    and [clock_adc_10]. *)
val clocks : Pin.t list

(** The ten slide switches: [sw\[0\]] to [sw\[9\]]. *)
val switches : Pin.t list

(** The two pushbuttons with Schmitt-trigger inputs for the mechanical contacts. *)
val keys : Pin.t list

(** The ten red LEDs: [ledr\[0\]] to [ledr\[9\]]. *)
val leds : Pin.t list

(** Six digits, [hex0] to [hex5]: of eight bits each. Bit 7 is the decimal point segment. *)
val seven_segment : Pin.t list

(** The VGA connector: 4 bits per colour through a resistor ladder, plus hsync and vsync. *)
val vga : Pin.t list

(** The 64 MB SDRAM (ISSI IS42S16320D-7TL): 16 data bits, 13 row, 10 column and 2 bank
    address bits. Terasic calls the byte masks DRAM_LDQM and DRAM_UDQM. Here they are
    [dram_dqm\[0\]] and [dram_dqm\[1\]]. *)
val sdram : Pin.t list

(** The 36 I/O pins of the 40-pin GPIO header. *)
val gpio : Pin.t list

(** The Arduino Uno R3 header: [arduino_io] then [arduino_reset_n]. *)
val arduino : Pin.t list

(** The header's 16 digital I/O pins: [arduino_io\[0\]] to [arduino_io\[15\]]. *)
val arduino_io : Pin.t list

(** The header's reset line (active low) *)
val arduino_reset_n : Pin.t list

(** The ADXL345 accelerometer's SPI pins. The schematic numbers its two interrupts from 1,
    and [g_sensor_int] numbers them from 0, as the port does: INT1 is bit 0. *)
val accelerometer : Pin.t list

(** Every group above, named, in .qsf order. [De10_lite.Pins.core] is the first five. The
    rest reach a project through the peripheral that uses them. *)
val groups : (string * Pin.t list) list

(** Every pin in [groups]. *)
val all : Pin.t list
