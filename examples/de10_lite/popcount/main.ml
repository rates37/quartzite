(* main.ml *)

(* The entry point. [Project.main] gives every example the same command line: with no
   arguments it prints Verilog, and -emit-project / -compile / -program do the rest.
   -emit-project also copies popcount.v into the project directory, so the Quartus
   compile reads a file next to the .qsf. *)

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
    (* HEX5 to HEX1 are blank, so their segments are tied off, as is the decimal point of
       every display. *)
  ; 15610
    (* No output depends on the keys, clock_50, clock2_50 or clock_adc_10. The design is
       combinational and the power-on reset counter drives nothing. All of them are still
       assigned, so that the fitter never defaults an unassigned pin to 2.5 V. *)
  ; 15714 (* Incomplete I/O assignments, due to the same unused pins as above. *)
  ; 21074 (* The header for 15610. *)
  ; 332049
    (* The board's false path from the switches and keys to [all_registers] is ignored,
       because that collection is empty. Every output here is combinational, so the
       power-on reset counter drives nothing and the fitter removes it, leaving the design
       with no registers at all. *)
  ]
;;

let () = Popcount.Board.main ~allowed_message_codes Popcount.create
