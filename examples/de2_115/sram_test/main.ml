open Sram_test.Board

let message_policy =
  Message_policy.create
    [ Message_policy.allow
        13024
        ~because:"output pins stuck at VCC or GND: the header for the ones below"
    ; Message_policy.allow
        13410
        ~because:
          "the displays this design does not use, the green LEDs, every red LED above \
           LED 1 and the VGA and SDRAM pins are tied off, and sram_ce_n is held low, \
           since there is one chip"
    ]
;;

let () = main_simple ~message_policy (Sram_test.create ?words:None)
