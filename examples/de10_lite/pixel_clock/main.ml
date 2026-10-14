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
           LEDs this design does not drive"
    ; Message_policy.allow
        15610
        ~because:
          "no output depends on the switches, the keys, clock2_50 or clock_adc_10. All \
           of them are still assigned, so that the fitter never defaults an unassigned \
           pin to 2.5 V"
    ; Message_policy.allow
        15714
        ~because:"incomplete I/O assignments, due to the same unused pins as 15610"
    ; Message_policy.allow 21074 ~because:"the header for 15610"
    ]
;;

let () = main ~message_policy Pixel_clock.create
