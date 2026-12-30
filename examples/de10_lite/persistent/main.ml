open Persistent.Board

let message_policy =
  Message_policy.combine
    Persistent.Ufm.message_policy
    (Message_policy.create
       [ Message_policy.allow
           13024
           ~because:"output pins stuck at VCC or GND: the header for the ones below"
       ; Message_policy.allow
           13410
           ~because:"the LEDs, displays and other peripherals' pins this design ties off"
       ])
;;

let () = main ~message_policy (Persistent.create ?spec:None ?contents:None ?words:None)
