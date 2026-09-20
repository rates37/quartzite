(* main.ml *)
open Popcount.Board

(* The entry point. [Project.main] gives every example the same command line: with no
   arguments it prints Verilog, and -emit-project / -compile / -program do the rest.
   -emit-project also copies popcount.v into the project directory, so the Quartus
   compile reads a file next to the .qsf. *)

(* What this design itself produces, with the reason each message is acceptable. The
   policy every compile starts from, and the one every design on this board starts from,
   are combined in by [main]. A compile emitting anything else fails, so a new warning
   shows up as a change here. Look a code up in Intel's message list before adding it. *)
let message_policy =
  Message_policy.create
    [ Message_policy.allow
        10036
        ~because:
          "an eight-bit zero assigned and never read, at the declaration of the power-on \
           reset counter. Hardcaml emits the constant a register would clear to whether \
           or not the register has a clear, and this design has no other eight-bit \
           register to share it with. Quartus drops it"
    ; Message_policy.allow
        13024
        ~because:"output pins stuck at VCC or GND: the header for the ones below"
    ; Message_policy.allow
        13410
        ~because:
          "HEX5 to HEX1 are blank, so their segments are tied off, as is the decimal \
           point of every display"
    ; Message_policy.allow
        15610
        ~because:
          "no output depends on the keys, clock_50, clock2_50 or clock_adc_10. The \
           design is combinational and the power-on reset counter drives nothing. All of \
           them are still assigned, so that the fitter never defaults an unassigned pin \
           to 2.5 V"
    ; Message_policy.allow
        15714
        ~because:"incomplete I/O assignments, due to the same unused pins as 15610"
    ; Message_policy.allow 21074 ~because:"the header for 15610"
    ; Message_policy.allow
        332049
        ~because:
          "the board's false path from the switches and keys to [all_registers] is \
           ignored, because that collection is empty. Every output here is \
           combinational, so the power-on reset counter drives nothing and the fitter \
           removes it, leaving the design with no registers at all"
    ]
;;

let () = main ~message_policy Popcount.create
