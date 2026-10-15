open Jtag_console.Board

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
             "LEDR9 and LEDR8 are above the 8-bit byte, and the decimal points and HEX5 \
              to HEX2 are blank"
       ; Message_policy.allow
           15610
           ~because:
             "no output depends on the switches, KEY1, clock2_50 or clock_adc_10. All of \
              them are still assigned, so that the fitter never defaults an unassigned \
              pin to 2.5 V"
       ; Message_policy.allow 21074 ~because:"the header for 15610"
       ; Message_policy.allow
           15714
           ~because:"incomplete I/O assignments, due to the same unused pins as 15610"
       ])
;;

let () = main ~message_policy Jtag_console.create
