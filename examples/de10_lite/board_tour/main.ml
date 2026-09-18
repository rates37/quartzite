(* main.ml *)

(* The entry point. [Project.main] gives every example the same command line: with no
   arguments it prints Verilog, and -emit-project / -compile / -program do the rest. *)

(* The warnings this design itself produces, with the reason each is acceptable. The
   codes every compile emits, and the ones every design on this board emits, are added by
   [main]. A compile emitting anything else fails, so a new warning shows up as a change
   here. Look a code up in Intel's message list before adding it. *)
let allowed_message_codes =
  [ 13024 (* Output pins stuck at VCC or GND: the header for the ones below. *)
  ; 13410
    (* The decimal points and the segments of the two blanked displays are tied off. *)
  ; 15610
    (* No output depends on clock2_50 or clock_adc_10. The board has three clock pins and
       this design uses one, but all three are still assigned so that the fitter never
       defaults an unassigned pin to 2.5 V. *)
  ; 15714 (* Incomplete I/O assignments, due to the same unused clock pins as above. *)
  ; 21074 (* The header for 15610. *)
  ]
;;

let () = Board_tour.Board.main_simple ~allowed_message_codes Board_tour.create
