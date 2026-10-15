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
              green LEDs are tied off"
       ; Message_policy.allow
           15610
           ~because:
             "no output depends on the switches, KEY3 to KEY1, clock2_50 or clock3_50. \
              All of them are still assigned, so that the fitter never defaults an \
              unassigned pin to a wrong I/O standard"
       ; Message_policy.allow 21074 ~because:"the header for 15610"
       ; Message_policy.allow
           15714
           ~because:
             "incomplete I/O assignments: the fitter lists every output as \"Missing \
              drive strength and slew rate\". The Intel reference project sets neither"
       ])
;;

let () = main ~message_policy Jtag_console_de2_115.Jtag_console.create
