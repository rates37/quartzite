(* io_bank.mli *)
open! Base

(** Checks a board's pin table against the invariant the fitter enforces: every pin in one
    I/O bank must sit at the same supply voltage.

    Quartus catches this late. A 2.5 V pin transcribed into a bank whose other pins are
    3.3 V passes analysis and synthesis and then stops the fitter minutes later with

    {v
      Error (169026): Pin hex3[3] with I/O standard assignment 2.5 V is
      incompatible with I/O bank 7 ... which has a VCCIO requirement of 3.3V
      Error (171000): Can't fit design in device
    v}

    naming one side of the conflict. The same fold over the same data can run in
    milliseconds from [Board.Make] and names both sides.

    This is a check, not a solver. It picks no I/O standards and assigns no banks. The
    board's pin table stays the source of truth. *)

(** The supply voltage an I/O standard requires, in volts.

    Compatibility is a property of the voltage, not of the constructor: 3.3-V LVTTL,
    3.3-V LVCMOS and 3.3 V Schmitt Trigger share a bank, which the DE10-Lite's
    pushbuttons and LEDs do on the board.

    [None] for [Io_standard.Other] and for [Lvds], whose VCCIO depends on the family and
    on whether the pin is a driver or a receiver. A pin whose voltage is unknown is left
    out of the comparison rather than guessed at; [unknown_vccio] lists them.

    A MAX 10 compile settled the 3.3 V row against the 2.5 V one, by placing a 2.5 V pin
    in a bank of 3.3-V LVTTL and 3.3 V Schmitt Trigger pins and reading error 169026 out
    of the fitter.

    TODO: the other rows read the voltage out of the standard's name and no compile has
    been near them. [Sstl_2_class_i] at 2.5 V and [Sstl_18_class_i] at 1.8 V are the two
    that do not carry their voltage in the name. *)
val vccio_volts : Io_standard.t -> float option

(** The pins [check] leaves out, because [vccio_volts] of their I/O standard is [None].

    Exposed so a board's own test can print the list. A skipped pin is a hole in the
    check, and a hole nobody prints is a hole nobody notices. *)
val unknown_vccio : Pin.t list -> Pin.t list

(** Groups the pins by bank and reports every bank holding more than one supply voltage.

    [pin_banks] maps a physical pin to the bank it is in, for one exact package. A bank is
    named by the string the .pin file writes, because MAX 10 splits bank 1 into 1A and 1B
    and each has its own VCCIO supply. A 3.3 V pin in bank 1A and a 2.5 V pin in bank 1B
    compile together on a 10M50; two pins at those voltages in 1A do not. Both
    spellings of a location work: the ".pin" file writes "A8" and a ".qsf" writes
    "PIN_A8", and each is matched case-insensitively against the other.

    Also an error if a pin's location is not in [pin_banks] at all, which means a location
    that the package does not have or one that carries power rather than signal. Only pins
    that can carry a bank appear in the map.

    The error text is meant to be read, so it is formatted lines rather than a sexp:

    {v
      I/O bank 7 has pins requiring different supply voltages
        3.3 V: ledr[0] (PIN_A8), and 21 others
        2.5 V: hex3[3] (PIN_C17)
    v} *)
val check : pin_banks:(string * string) list -> Pin.t list -> unit Or_error.t
