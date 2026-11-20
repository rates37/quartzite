open Vga_bars.Board

let message_policy =
  Message_policy.combine Vga_bars.Dac.message_policy
  @@ Message_policy.create
       [ Message_policy.allow
           10036
           ~because:
             "an eight-bit zero assigned and never read, at the declaration of the \
              power-on reset counter. Hardcaml emits the constant a register would clear \
              to whether or not the register has a clear, and this design has no other \
              eight-bit register to share it with. Quartus drops it. A DE10-Lite compile \
              raises it and a DE2-115 compile does not"
       ; Message_policy.allow
           13024
           ~because:"output pins stuck at VCC or GND: the header for the ones below"
       ; Message_policy.allow
           13410
           ~because:
             "the displays, every LED above LED 0, and the pins of the parts this design \
              does not use are tied off"
       ]
;;

let () = main ~message_policy Vga_bars.create
