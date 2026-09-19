(* de2_115/pins.mli *)
open! Base
open Quartzite

(** The DE2-115 pin table.

    Extracted from Intel's University Program reference project, which ships with Quartus
    at

    {v
      University_Program/Computer_Systems/DE2-115/DE2-115_Computer/verilog/
        DE2_115_Computer.qsf
    v}

    A trimmed copy of that file is committed at [test/reference/de2_115.qsf], and
    [Board_tests] checks this table against it. Port names are Intel's, lowercased to
    match the Verilog that Hardcaml emits.

    The rest of the board's pins (VGA, SDRAM, SRAM, flash, Ethernet, audio, the LCD, the
    GPIO and HSMC headers) are not transcribed yet. They arrive with the peripherals that
    use them.

    Every pin carries an explicit I/O standard. An unassigned pin defaults to 2.5 V, which
    makes a bank holding 3.3 V pins unfittable. *)

(** Three 50 MHz clock inputs, in the order [De2_115] declares them: [clock_50],
    [clock2_50], [clock3_50]. *)
val clocks : Pin.t list

(** The eighteen slide switches, [sw0] to [sw17]. *)
val switches : Pin.t list

(** The four pushbuttons. *)
val keys : Pin.t list

(** The eighteen red LEDs, [ledr0] to [ledr17]. *)
val leds : Pin.t list

(** The nine green LEDs, [ledg0] to [ledg8]. The board's [Peripherals] carries these,
    since a green LED bank is not something every board has. *)
val green_leds : Pin.t list

(** Eight digits, [hex0] to [hex7], seven bits each. None of them has a decimal point.

    The digits straddle two I/O banks. HEX0 to HEX2 and segments 0 and 1 of HEX3 are in a
    2.5 V bank, and the rest are in a 3.3 V one, so HEX3 is written as two buses. *)
val seven_segment : Pin.t list

(** Every group above, named, in the order they appear in the generated [.qsf].
    [De2_115.Basic.Pins.core] takes all but [green_leds], which reaches a project through
    the board's [Peripherals]. *)
val groups : (string * Pin.t list) list

(** Every pin in [groups], flattened. *)
val all : Pin.t list
