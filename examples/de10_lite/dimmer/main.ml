open Dimmer.Board

let message_policy =
  Message_policy.create
    [ Message_policy.allow
        10036
        ~because:
          "a constant 1 assigned and never read. Every counter here is enabled by [vdd], \
           and Hardcaml emits the constant even though an always-enabled register needs \
           no enable term in the Verilog. Quartus drops it"
    ; Message_policy.allow
        13024
        ~because:"output pins stuck at VCC or GND: the header for the ones below"
    ; Message_policy.allow
        13410
        ~because:
          "the decimal points, the two blanked displays, LEDR8 and the VGA and SDRAM \
           pins are tied off"
    ]
;;

let () = main_simple ~message_policy Dimmer.create
