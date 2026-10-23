open Jtag_console_de2_115.Jtag_console.Board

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
             "LEDR17 to LEDR8 are above the 8-bit byte, HEX7 to HEX2 are blank, and the \
              green LEDs and the VGA, SRAM and SDRAM pins are tied off"
       ])
;;

let () = main ~message_policy Jtag_console_de2_115.Jtag_console.create
