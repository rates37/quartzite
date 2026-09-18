(* main.ml *)

(* The entry point. [Project.main] gives every example the same command line: with no
   arguments it prints Verilog, and -emit-project / -compile / -program do the rest. *)

(* Every warning this design is known to produce, with the reason it is acceptable. A
   compile that emits anything else fails so a new warning shows up as a change here.
   Look a code up in Intel's message list before adding it. *)
let allowed_message_codes =
  [ 13024 (* Output pins stuck at VCC or GND: the header for the ones below. *)
  ; 13410
    (* HEX5, LEDG5 and LEDG4 are tied off, and so is segment b of HEX4, which shows
       switches 17 and 16 and so only ever reads 0 to 3. *)
  ; 15714
    (* Incomplete I/O assignments: the fitter's I/O Assignment Warnings panel lists every
       output as "Missing drive strength and slew rate". The Intel reference project sets
       neither, and nothing driving an LED needs them. *)
  ; 18236 (* NUM_PARALLEL_PROCESSORS is not set in the .qsf. *)
  ; 169177
    (* AN 447, for the three 3.3 V clock inputs. Every other pin this design uses is
       2.5 V. *)
  ; 292013
    (* LogicLock is a licensed feature and development done with Quartus Prime Lite. *)
  ]
;;

let () =
  Board_tour_de2_115.Board_tour.Board.main_simple
    ~allowed_message_codes
    (Board_tour_de2_115.Board_tour.create ?clock_spec:None ?other_clock_specs:None)
;;
