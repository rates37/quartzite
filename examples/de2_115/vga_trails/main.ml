open Vga_trails_de2_115.Vga_trails.Board

let message_policy =
  Message_policy.combine Quartzite_drivers.Vga.Adv7123.message_policy
  @@ Message_policy.create
       [ Message_policy.allow
           13024
           ~because:"output pins stuck at VCC or GND: the header for the ones below"
       ; Message_policy.allow
           13410
           ~because:
             "every red LED above LED 0, the green LEDs, HEX7 to HEX4, vga_sync_n and \
              the SRAM and SDRAM pins are tied off"
       ; Message_policy.allow
           276027
           ~because:
             "the framebuffer, a dual-clock RAM. A pixel written while the picture reads \
              it shows wrong for one frame at most"
       ]
;;

let () = main ~message_policy Vga_trails_de2_115.Vga_trails.create
