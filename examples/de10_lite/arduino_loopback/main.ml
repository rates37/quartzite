open Arduino_loopback.Board

let message_policy =
  Message_policy.create
    [ Message_policy.allow
        13024
        ~because:"output pins stuck at VCC or GND: the header for the ones below"
    ; Message_policy.allow
        13410
        ~because:"the decimal points and the VGA, SDRAM and GPIO pins are tied off"
    ]
;;

let () = main_simple ~message_policy (Arduino_loopback.create ?phase_cycles:None)
