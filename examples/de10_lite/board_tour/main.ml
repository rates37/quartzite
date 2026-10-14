open Board_tour.Board

let message_policy =
  Message_policy.create
    [ Message_policy.allow
        13024
        ~because:"output pins stuck at VCC or GND: the header for the ones below"
    ; Message_policy.allow
        13410
        ~because:
          "the decimal points and the segments of the two blanked displays are tied off"
    ; Message_policy.allow
        15610
        ~because:
          "no output depends on clock2_50 or clock_adc_10. The board has three clock \
           pins and this design uses one, but all three are still assigned so that the \
           fitter never defaults an unassigned pin to 2.5 V"
    ; Message_policy.allow
        15714
        ~because:"incomplete I/O assignments, due to the same unused clock pins as 15610"
    ; Message_policy.allow 21074 ~because:"the header for 15610"
    ]
;;

let () = main_simple ~message_policy Board_tour.create
