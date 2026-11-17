open! Base

(** Checks a board's pin table against the rule the fitter enforces: "every pin in one I/O
    bank runs at the same supply voltage".

    Quartus reports a violation late. A 2.5 V pin in a bank of 3.3 V pins passes analysis
    and synthesis, then stops the fitter minutes later with a message like:

    {v
      Error (169026): Pin hex3[3] with I/O standard assignment 2.5 V is
      incompatible with I/O bank 7 ... which has a VCCIO requirement of 3.3V
      Error (171000): Can't fit design in device
    v}

    That message names one side of the conflict. The same check runs in milliseconds from
    [Board.Make] and names both sides.

    This only checks. It doesn't pick I/O standards or assigns banks. The board's pin
    table is the source of truth. *)

(** The supply voltage an I/O standard requires, in volts.

    Compatibility depends on the voltage, not the specific constructor. E.g.,
    3.3-V LVTTL, 3.3-V LVCMOS and 3.3 V Schmitt Trigger share a bank, as the DE10-Lite
    pushbuttons and LEDs do.

    [None] for [Io_standard.Other], and for [Lvds], whose VCCIO depends on the family and
    on the direction of the pin. A pin with an unknown voltage is left out of the
    comparison, and [unknown_vccio] lists them.

    A compile for the 10M50 and one for the EP4CE115, with pins left unplaced, put each
    known standard in a bank at this voltage. That includes [Sstl_2_class_i] at 2.5 V and
    [Sstl_18_class_i] at 1.8 V, whose names do not give their voltage. *)
val vccio_volts : Io_standard.t -> float option

(** The pins [check] skips because [vccio_volts] of their I/O standard is [None].

    Exposed so a board's test can print the list. *)
val unknown_vccio : Pin.t list -> Pin.t list

(** Groups the pins by bank and reports every bank holding more than one supply voltage.

    [pin_banks] maps a device pin to its bank, for one package. A bank is named as the .pin
    file names it, because MAX 10 splits bank 1 into 1A and 1B and each has its own VCCIO
    supply. On a 10M50, a 3.3 V pin in 1A and a 2.5 V pin in 1B compile together, while
    those two voltages in 1A do not. Both spellings of a location work: a .pin file writes
    "A8" and a .qsf writes "PIN_A8", and the two are matched.

    Also an error if a pin's location is absent from [pin_banks], which means a location
    the package does not have or one that carries power. Only pins that can carry a signal
    appear in the map.

    The error is formatted lines, not a sexp, so it can be read:

    {v
      I/O bank 7 has pins requiring different supply voltages
        3.3 V: ledr[0] (PIN_A8), and 21 others
        2.5 V: hex3[3] (PIN_C17)
    v} *)
val check : pin_banks:(string * string) list -> Pin.t list -> unit Or_error.t
