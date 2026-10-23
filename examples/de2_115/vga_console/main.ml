open Vga_console_de2_115.Vga_console.Board

let message_policy =
  Message_policy.combine
    (Message_policy.combine
       Quartzite.Jtag_uart.message_policy
       Quartzite_drivers.Vga.Adv7123.message_policy)
    (Message_policy.create
       [ Message_policy.allow
           13024
           ~because:"output pins stuck at VCC or GND: the header for the ones below"
       ; Message_policy.allow
           13410
           ~because:
             "every red LED above LED 0, the green LEDs, HEX7 to HEX2, vga_sync_n and \
              the SRAM and SDRAM pins are tied off"
       ; Message_policy.allow
           18550
           ~because:
             "the JTAG UART's send FIFO, which is never written: this design sends \
              nothing back to the terminal"
       ; Message_policy.allow
           276027
           ~because:
             "the text buffer, a dual-clock RAM. A character written while the picture \
              reads the same cell shows wrong for one frame at most"
       ])
;;

let () = main ~message_policy Vga_console_de2_115.Vga_console.create
