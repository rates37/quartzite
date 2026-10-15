open Probe_counter.Board

let message_policy =
  Message_policy.combine
    Quartzite.Probe.message_policy
    (Message_policy.create
       [ Message_policy.allow
           10036
           ~because:
             "a constant assigned and never read. Hardcaml emits the enable of an \
              always-enabled counter, and Quartus drops it"
       ; Message_policy.allow
           13024
           ~because:"output pins stuck at VCC or GND: the header for the ones below"
       ; Message_policy.allow
           13410
           ~because:"every display is blank and the green LEDs are tied off"
       ; Message_policy.allow
           15610
           ~because:
             "no output depends on the switches, the keys, clock2_50 or clock3_50. All \
              of them are still assigned, so that the fitter never defaults an \
              unassigned pin to a wrong I/O standard"
       ; Message_policy.allow 21074 ~because:"the header for 15610"
       ; Message_policy.allow
           15714
           ~because:
             "incomplete I/O assignments: the fitter lists every output as \"Missing \
              drive strength and slew rate\". The Intel reference project sets neither"
       ])
;;

let () = main ~message_policy Probe_counter.create
