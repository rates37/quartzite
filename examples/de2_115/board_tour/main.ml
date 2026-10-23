open Board_tour_de2_115.Board_tour.Board

let message_policy =
  Message_policy.create
    [ Message_policy.allow
        13024
        ~because:"output pins stuck at VCC or GND: the header for the ones below"
    ; Message_policy.allow
        13410
        ~because:
          "HEX5, LEDG5, LEDG4 and the VGA, SRAM and SDRAM pins are tied off, and so is \
           segment b of HEX4, which shows switches 17 and 16 and so only ever reads 0 to \
           3"
    ]
;;

let () =
  main_simple
    ~message_policy
    (Board_tour_de2_115.Board_tour.create ?spec:None ?other_specs:None)
;;
