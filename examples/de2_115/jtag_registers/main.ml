open Jtag_registers_de2_115.Jtag_registers.Board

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
             "HEX7 to HEX4 are blanked, and the green LEDs and the VGA, SRAM and SDRAM \
              pins are tied off"
       ])
;;

let () = main ~message_policy Jtag_registers_de2_115.Jtag_registers.create
