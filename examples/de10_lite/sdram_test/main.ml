open Sdram_test.Board

let message_policy =
  Message_policy.combine
    Quartzite_drivers.Sdram.message_policy
    (Message_policy.create
       [ Message_policy.allow
           13024
           ~because:"output pins stuck at VCC or GND: the header for the ones below"
       ; Message_policy.allow
           13410
           ~because:
             "LEDR8 to LEDR2, the decimal points, HEX3, HEX2 and the VGA pins are tied \
              off, and dram_cs_n is low in every command the controller sends"
       ])
;;

let () = main ~message_policy (Sdram_test.create ?words:None)
