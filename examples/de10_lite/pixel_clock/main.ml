open Pixel_clock.Board

let message_policy =
  Message_policy.create
    [ Message_policy.allow
        10036
        ~because:
          "an eight-bit zero assigned and never read, at the declaration of the power-on \
           reset counter. Hardcaml emits the constant a register would clear to whether \
           or not the register has a clear, and this design has no other eight-bit \
           register to share it with. Quartus drops it"
    ; Message_policy.allow
        13024
        ~because:"output pins stuck at VCC or GND: the header for the ones below"
    ; Message_policy.allow
        13410
        ~because:
          "the displays show constants, so their segments are tied off, as are the seven \
           LEDs this design does not drive and the VGA and SDRAM pins"
    ]
;;

let () = main ~message_policy Pixel_clock.create
