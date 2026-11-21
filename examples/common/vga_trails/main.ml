open Vga_trails.Board

let message_policy =
  Message_policy.combine Vga_trails.Dac.message_policy
  @@ Message_policy.create
       [ Message_policy.allow
           13024
           ~because:"output pins stuck at VCC or GND: the header for the ones below"
       ; Message_policy.allow
           13410
           ~because:
             "every LED above LED 0, the decimal points, the displays left of the four \
              rightmost, and the pins of the parts this design does not use are tied off"
       ; Message_policy.allow
           276027
           ~because:
             "the framebuffer, a dual-clock RAM. A pixel written while the picture reads \
              it shows wrong for one frame at most"
       ]
;;

let () = main ~message_policy Vga_trails.create
