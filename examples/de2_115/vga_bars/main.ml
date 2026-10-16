open Vga_bars_de2_115.Vga_bars.Board

let message_policy =
  Message_policy.create
    [ Message_policy.allow
        13024
        ~because:"output pins stuck at VCC or GND: the header for the ones below"
    ; Message_policy.allow
        13410
        ~because:
          "the displays, the green LEDs and every red LED above LED 0 are tied off, and \
           vga_sync_n is held low to turn off the DAC's sync on green"
    ; Message_policy.allow
        15064
        ~because:
          "the DAC's clock pin is the inverted pixel clock, which leaves the PLL through \
           ordinary routing. At 25 MHz the DAC samples half a pixel after the data \
           changes, and the timing report shows the margin with that routing included"
    ]
;;

let () = main ~message_policy Vga_bars_de2_115.Vga_bars.create
