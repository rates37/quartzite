open Gpio_loopback_de2_115.Gpio_loopback.Board

let message_policy =
  Message_policy.create
    [ Message_policy.allow
        13024
        ~because:"output pins stuck at VCC or GND: the header for the ones below"
    ; Message_policy.allow
        13410
        ~because:"the displays and every LED above LED 1 are tied off"
    ; Message_policy.allow
        15610
        ~because:
          "no output depends on the keys, the switches above SW0 or the other clock \
           inputs. They are still assigned, so the fitter never gives an unassigned pin \
           2.5 V"
    ; Message_policy.allow 21074 ~because:"the header for 15610"
    ; Message_policy.allow
        15714
        ~because:"incomplete I/O assignments, due to the same unused pins as 15610"
    ; Message_policy.allow
        13009
        ~because:
          "GPIO 0's output enable is always 1, so its tristate buffer always drives"
    ; Message_policy.allow 13010 ~because:"the node under 13009, gpio[0]"
    ; Message_policy.allow
        10036
        ~because:
          "two constants the generated Verilog declares and folds into wider ones, so \
           neither is read"
    ]
;;

let () = main_simple ~message_policy Gpio_loopback_de2_115.Gpio_loopback.create
