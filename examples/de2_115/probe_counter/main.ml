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
           ~because:
             "every display is blank, and the green LEDs and the VGA, SRAM and SDRAM \
              pins are tied off"
       ])
;;

let () = main ~message_policy Probe_counter.create
