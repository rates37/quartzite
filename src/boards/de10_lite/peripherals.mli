open! Base
open Quartzite

(** The DE10-Lite's peripherals beyond the switches, keys, LEDs and displays. None are wired
    up yet.

    The board has VGA, SDRAM, a GPIO header, an Arduino header and an ADXL345
    accelerometer. Their pin assignments are in [Pins], and a peripheral's pins reach the
    generated .qsf through the peripheral. Can't be used yet.

    A peripheral added here needs its records written out transparently , like the DE2-115's
    green LEDs are *)
include Peripheral.S
