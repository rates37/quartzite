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
             "the decimal points, the two blanked displays and the VGA and SDRAM pins \
              are tied off"
       ])
;;

let () = main ~message_policy Jtag_registers.create
