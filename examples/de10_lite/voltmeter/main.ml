open Voltmeter.Board

let message_policy =
  Message_policy.combine
    Voltmeter.Adc.message_policy
    (Message_policy.create
       [ Message_policy.allow
           13024
           ~because:"output pins stuck at VCC or GND: the header for the ones below"
       ; Message_policy.allow
           13410
           ~because:"the LEDs, displays and other peripherals' pins this design ties off"
       ])
;;

let () = main ~message_policy (Voltmeter.create ?stimulus:None)
