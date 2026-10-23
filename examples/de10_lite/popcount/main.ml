open Popcount.Board

let message_policy =
  Message_policy.create
    [ Message_policy.allow
        13024
        ~because:"output pins stuck at VCC or GND: the header for the ones below"
    ; Message_policy.allow
        13410
        ~because:
          "HEX5 to HEX1 are blank, so their segments are tied off, as are the decimal \
           point of every display and the VGA and SDRAM pins"
    ; Message_policy.allow
        332049
        ~because:
          "the board's false path from the switches and keys to [all_registers] is \
           ignored, because that collection is empty. Every output here is \
           combinational, so the power-on reset counter drives nothing and the fitter \
           removes it, leaving the design with no registers at all"
    ; Message_policy.allow
        332068
        ~because:
          "no clocks are defined because the design has none: with no register, nothing \
           reads clock_50, so the top level has no clock input to constrain"
    ]
;;

let () = main ~message_policy Popcount.create
