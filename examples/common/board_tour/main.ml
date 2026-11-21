open Board_tour.Board

let message_policy =
  Message_policy.create
    [ Message_policy.allow
        13024
        ~because:"output pins stuck at VCC or GND: the header for the ones below"
    ; Message_policy.allow
        13410
        ~because:
          "the decimal points, any display between the counter and the switches, and the \
           pins of every part besides the switches, keys, LEDs and displays are tied off"
    ]
;;

let () = main_simple ~message_policy Board_tour.create
