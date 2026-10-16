open! Base
open Quartzite

(** The DE2-115 pin table.

    Extracted from Intel's University Program reference project, which comes with Quartus
    default at:

    {v
      University_Program/Computer_Systems/DE2-115/DE2-115_Computer/verilog/
        DE2_115_Computer.qsf
    v}

    A trimmed copy is at [test/reference/de2_115.qsf], and [Board_tests] checks this table
    against it. Port names are Intel's, lowercased to match the Verilog Hardcaml emits.

    TODO: the pins for SDRAM, SRAM, flash, Ethernet, audio, the LCD and the HSMC
    header are not transcribed. Add each with the peripheral that uses it.

    Every pin has an explicit I/O standard. Quartus gives an unassigned pin 2.5 V, and a
    2.5 V pin in a bank of 3.3 V pins cannot be fitted. *)

(** Three 50 MHz clock inputs in the order [De2_115] declares them: [clock_50],
    [clock2_50], [clock3_50]. *)
val clocks : Pin.t list

(** The eighteen slide switches: [sw\[0\]] to [sw\[17\]]. *)
val switches : Pin.t list

(** Four pushbuttons. *)
val keys : Pin.t list

(** The eighteen red LEDs: [ledr\[0\]] to [ledr\[17\]]. *)
val leds : Pin.t list

(** The nine green LEDs: [ledg\[0\]] to [ledg\[8\]]. The board's [Peripherals] holds
    these since not every board has a green LED bank. *)
val green_leds : Pin.t list

(** Eight digits: [hex0] to [hex7], seven bits each, with no linked decimal point segment.

    The digits span two I/O banks. HEX0 to HEX2 and segments 0 and 1 of HEX3 are in a
    2.5 V bank, and the rest are in a 3.3 V bank, so HEX3 is two buses. *)
val seven_segment : Pin.t list

(** The 36 I/O pins of the 40-pin GPIO header (JP5): [gpio\[0\]] to [gpio\[35\]].

    The header is on FPGA bank 4, whose VCCIO jumper JP6 selects: pins 1-2 give 1.5 V, 3-4
    give 1.8 V, 5-6 give 2.5 V and 7-8 give 3.3 V, the default, per the JP6 table in the
    expansion header section of the DE2-115 User Manual. These assignments are 3.3 V LVTTL
    and assume the default. A board with JP6 moved needs the matching I/O standard here. *)
val gpio : Pin.t list

(** The VGA connector, through an ADV7123 DAC: 8 bits per colour ([vga_r], [vga_g],
    [vga_b]), hsync and vsync, and the DAC's clock ([vga_clk]), blanking ([vga_blank_n])
    and sync-on-green ([vga_sync_n]) inputs. *)
val vga : Pin.t list

(** Every group above (named) in .qsf order. [De2_115.Pins.core] is every group except
    [green_leds], [gpio] and [vga], which reach a project through the board's [Peripherals]. *)
val groups : (string * Pin.t list) list

(** Every pin in [groups]. *)
val all : Pin.t list
