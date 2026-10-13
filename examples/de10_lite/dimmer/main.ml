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
        ~because:"the decimal points, the two blanked displays and LEDR8 are tied off"
    ; Message_policy.allow
        15610
        ~because:
          "no output depends on the switches, KEY1, clock2_50 or clock_adc_10. All of \
           them are still assigned, so that the fitter never defaults an unassigned pin \
           to 2.5 V"
    ; Message_policy.allow
        15714
        ~because:"incomplete I/O assignments, due to the same unused pins as 15610"
    ; Message_policy.allow 21074 ~because:"the header for 15610"
    ]
;;

let () = main_simple ~message_policy Dimmer.create
