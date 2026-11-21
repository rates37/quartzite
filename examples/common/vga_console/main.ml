open Vga_console.Board

let message_policy =
  Message_policy.combine
    (Message_policy.combine
       Quartzite.Jtag_uart.message_policy
       Vga_console.Dac.message_policy)
    (Message_policy.create
       [ Message_policy.allow
           13024
           ~because:"output pins stuck at VCC or GND: the header for the ones below"
       ; Message_policy.allow
           13410
           ~because:
             "every LED above LED 0, the decimal points, every display but the two \
              rightmost, and the pins of the parts this design does not use are tied off"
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

let () = main ~message_policy Vga_console.create
