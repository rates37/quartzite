(* sdram_test with Intel's SDRAM controller in place of the native one. *)

open Sdram_test.Board

let message_policy =
  Message_policy.combine_all
    [ Quartzite_drivers.Sdram.message_policy
    ; Sdram_test.Sdram.Intel.message_policy
    ; Message_policy.create
        [ Message_policy.allow
            13024
            ~because:"output pins stuck at VCC or GND: the header for the ones below"
        ; Message_policy.allow
            13410
            ~because:
              "LEDR8 to LEDR2, the decimal points, HEX3, HEX2 and the VGA pins are tied \
               off, and the controller holds dram_cke high and the byte masks low"
        ]
    ]
;;

let () = main ~message_policy (Sdram_test.create ?words:None ~backend:`Intel)
