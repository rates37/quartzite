open Vga_bars_de2_115.Vga_bars.Board

let message_policy =
  Message_policy.combine Quartzite_drivers.Vga.Adv7123.message_policy
  @@ Message_policy.create
       [ Message_policy.allow
           13024
           ~because:"output pins stuck at VCC or GND: the header for the ones below"
       ; Message_policy.allow
           13410
           ~because:
             "the displays, the green LEDs, every red LED above LED 0 and the SRAM and \
              SDRAM pins are tied off, and vga_sync_n is held low to turn off the DAC's \
              sync on green"
       ]
;;

let () = main ~message_policy Vga_bars_de2_115.Vga_bars.create
