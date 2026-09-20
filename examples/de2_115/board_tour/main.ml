(* main.ml *)
open Board_tour_de2_115.Board_tour.Board

(* The entry point. [Project.main] gives every example the same command line: with no
   arguments it prints Verilog, and -emit-project / -compile / -program do the rest. *)

(* What this design itself produces, with the reason each message is acceptable. The
   policy every compile starts from, and the one every design on this board starts from,
   are combined in by [main]. A compile emitting anything else fails, so a new warning
   shows up as a change here. Look a code up in Intel's message list before adding it. *)
let message_policy =
  Message_policy.create
    [ Message_policy.allow
        13024
        ~because:"output pins stuck at VCC or GND: the header for the ones below"
    ; Message_policy.allow
        13410
        ~because:
          "HEX5, LEDG5 and LEDG4 are tied off, and so is segment b of HEX4, which shows \
           switches 17 and 16 and so only ever reads 0 to 3"
    ; Message_policy.allow
        15714
        ~because:
          "incomplete I/O assignments: the fitter's I/O Assignment Warnings panel lists \
           every output as \"Missing drive strength and slew rate\". The Intel reference \
           project sets neither, and nothing driving an LED needs them"
    ]
;;

let () =
  main_simple
    ~message_policy
    (Board_tour_de2_115.Board_tour.create ?spec:None ?other_specs:None)
;;
