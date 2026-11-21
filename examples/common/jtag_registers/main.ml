open Jtag_registers.Board

let message_policy =
  Message_policy.combine
    Quartzite.Jtag_master.message_policy
    (Message_policy.create
       [ Message_policy.allow
           13024
           ~because:"output pins stuck at VCC or GND: the header for the ones below"
       ; Message_policy.allow
           13410
           ~because:
             "the decimal points, the displays left of the four rightmost, and the pins \
              of the parts this design does not use are tied off"
       ])
;;

let () = main ~message_policy Jtag_registers.create
