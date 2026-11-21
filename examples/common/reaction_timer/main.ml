open Reaction_timer.Board

let message_policy =
  Message_policy.create
    [ Message_policy.allow
        10036
        ~because:
          "an eight-bit zero assigned and never read, at the declaration of the power-on \
           reset counter. Hardcaml emits the constant a register would clear to whether \
           or not the register has a clear, and Quartus drops it. A DE10-Lite compile \
           raises it and a DE2-115 compile does not"
    ; Message_policy.allow
        13024
        ~because:"output pins stuck at VCC or GND: the header for the ones below"
    ; Message_policy.allow
        13410
        ~because:
          "every LED above LED 0, the decimal points but one, the displays left of the \
           four rightmost, and the pins of the parts this design does not use are tied \
           off"
    ]
;;

let () = main_simple ~message_policy Reaction_timer.create
