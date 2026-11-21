open Pong.Board

let message_policy =
  Message_policy.combine Pong.Dac.message_policy
  @@ Message_policy.create
       [ Message_policy.allow
           10036
           ~because:
             "a three-bit zero assigned and never read, at the declaration of the ball's \
              slope register. Hardcaml emits the constant a register would clear to by \
              default even when the register clears to another value, and this one \
              clears to 1. No other three-bit register shares it. Quartus drops it"
       ; Message_policy.allow
           13024
           ~because:"output pins stuck at VCC or GND: the header for the ones below"
       ; Message_policy.allow
           13410
           ~because:
             "every LED above LED 0, the decimal points, the displays left of the four \
              rightmost, and the pins of the parts this design does not use are tied off"
       ]
;;

let () = main ~message_policy Pong.create
