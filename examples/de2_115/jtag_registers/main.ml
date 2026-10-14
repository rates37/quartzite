open Jtag_registers_de2_115.Jtag_registers.Board

let message_policy =
  Message_policy.combine
    Quartzite.Jtag_master.message_policy
    (Message_policy.create
       [ Message_policy.allow
           13024
           ~because:"output pins stuck at VCC or GND: the header for the ones below"
       ; Message_policy.allow
           13410
           ~because:"HEX7 to HEX4 are blanked and the green LEDs are tied off"
       ; Message_policy.allow
           15610
           ~because:
             "no output depends on the keys, clock2_50 or clock3_50. All of them are \
              still assigned, so that the fitter never defaults an unassigned pin to a \
              wrong I/O standard"
       ; Message_policy.allow
           15714
           ~because:
             "incomplete I/O assignments: the fitter lists every output as \"Missing \
              drive strength and slew rate\". The Intel reference project sets neither"
       ; Message_policy.allow 21074 ~because:"the header for 15610"
       ])
;;

let () = main ~message_policy Jtag_registers_de2_115.Jtag_registers.create
