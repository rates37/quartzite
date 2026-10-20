open Sdram_test_de2_115.Sdram_test.Board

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
             "LEDR16 to LEDR2, HEX3, HEX2, HEX7, HEX6, the green LEDs and the VGA and \
              SRAM pins are tied off, and dram_cs_n is low in every command the \
              controller sends"
       ])
;;

let () = main ~message_policy (Sdram_test_de2_115.Sdram_test.create ?words:None)
