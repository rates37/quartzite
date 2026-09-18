(* main.ml *)

(* The entry point. [Project.main] gives every example the same command line: with no
   arguments it prints Verilog, and -emit-project / -compile / -program do the rest. *)

(* The warnings this design itself produces, with the reason each is acceptable. The
   codes every compile emits, and the ones every design on this board emits, are added by
   [main]. A compile emitting anything else fails, so a new warning shows up as a change
   here. Look a code up in Intel's message list before adding it. *)
let allowed_message_codes =
  [ 10036
    (* An eight-bit zero assigned and never read, at the declaration of the power-on
       reset counter. Hardcaml emits the constant a register would clear to whether or
       not the register has a clear, and this design has no other eight-bit register to
       share it with. Quartus drops it. *)
  ; 13024 (* Output pins stuck at VCC or GND: the header for the ones below. *)
  ; 13410
    (* The displays show constants, so their segments are tied off, as are the seven LEDs
       this design does not drive. *)
  ; 15610
    (* No output depends on the switches, the keys, clock2_50 or clock_adc_10. All of
       them are still assigned, so that the fitter never defaults an unassigned pin to
       2.5 V. *)
  ; 15714 (* Incomplete I/O assignments, due to the same unused pins as above. *)
  ; 21074 (* The header for 15610. *)
  ]
;;

let () = Pixel_clock.Board.main ~allowed_message_codes Pixel_clock.create
