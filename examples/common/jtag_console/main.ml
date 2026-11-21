open Jtag_console.Board

let message_policy =
  Message_policy.combine
    Quartzite.Jtag_uart.message_policy
    (Message_policy.create
       [ Message_policy.allow
           13024
           ~because:"output pins stuck at VCC or GND: the header for the ones below"
       ; Message_policy.allow
           13410
           ~because:
             "the LEDs above the 8-bit byte, the decimal points, every display but the \
              two rightmost, and the pins of the parts this design does not use are tied \
              off"
       ])
;;

let () = main ~message_policy Jtag_console.create
