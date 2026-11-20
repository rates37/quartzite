(* The board tour's shared tests. In simulation and on whichever boards are attached.

   Run with [dune build @hardware]. For each board: the suite in [Shared] runs against
   [Board_sim]. Then, if a Quartus install and that board are found then the board tour is
   built with -hil, compiled, programmed, and the same suite runs against the board. A
   board that is not attached is skipped. Each hardware run costs a Quartus compile of a
   minute or two (or longer for more complex designs, and based on host system specs). *)

open! Core
open Quartzite
open Hardware_shared

(* The tests' simulation clock. [Shared.settle] is a few cycles at this rate. *)
let slow (clock : Clock.t) = { clock with frequency_hz = 1_000 }

module Run (B : Board_intf.S) = struct
  module Sim = Board_sim.Make (B)
  module Hardware = Board_hardware.Make (B)
  module Project = Project.Make (B)

  let suite runtime t =
    Shared.board_tour
      runtime
      t
      ~num_switches:B.num_switches
      ~num_seven_segment:B.num_seven_segment
  ;;

  let sim design =
    let sim = Sim.create_simple ~clock:(slow B.primary_clock) design in
    Sim.release_reset sim;
    sim
  ;;

  (* [None] when no such board is attached. *)
  let hardware toolchain design ~project =
    match Hardware.create toolchain () with
    | Error _ -> None
    | Ok board ->
      Some
        (let open Or_error.Let_syntax in
         let dir = Sys_unix.getcwd () ^/ "build" ^/ B.sanitised_name in
         let (_ : Build_inputs.t) =
           Project.emit
             ~hil:true
             (fun _scope i -> design i)
             ~dir
             ~project
             ~quartus_version:(Toolchain.version toolchain)
         in
         printf "compiling a HIL build in %s\n%!" dir;
         let%bind (_ : Report.t) =
           Toolchain.compile ~on_output:ignore toolchain ~dir ~project
         in
         let%map () =
           Hardware.program board ~sof:(dir ^/ "output_files" ^/ project ^ ".sof")
         in
         board)
  ;;
end

module De10_lite = Run (Quartzite_de10_lite.De10_lite)
module De2_115 = Run (Quartzite_de2_115.De2_115)

let report ~board ~backend = printf "%s, %s: passed\n%!" board backend
let skip ~board reason = printf "%s, hardware: skipped, %s\n%!" board reason

let fail ~board error =
  raise_s [%message "Could not build or program the board" board (error : Error.t)]
;;

let () =
  let toolchain = Toolchain.find () in
  let de10_design =
    Board_tour_de10_lite.Board_tour.create
      ~spec:(slow Quartzite_de10_lite.De10_lite.primary_clock)
  in
  De10_lite.suite (module De10_lite.Sim) (De10_lite.sim de10_design);
  report ~board:"DE10-Lite" ~backend:"simulation";
  let de2_design =
    Board_tour_de2_115.Board_tour.create
      ~spec:(slow Quartzite_de2_115.De2_115.primary_clock)
  in
  De2_115.suite (module De2_115.Sim) (De2_115.sim de2_design);
  report ~board:"DE2-115" ~backend:"simulation";
  match toolchain with
  | Error _ ->
    skip ~board:"DE10-Lite" "no Quartus install found";
    skip ~board:"DE2-115" "no Quartus install found"
  | Ok toolchain ->
    (match
       De10_lite.hardware
         toolchain
         (Board_tour_de10_lite.Board_tour.create ?spec:None)
         ~project:"board_tour"
     with
     | None -> skip ~board:"DE10-Lite" "no board attached"
     | Some (Error error) -> fail ~board:"DE10-Lite" error
     | Some (Ok board) ->
       De10_lite.suite (module De10_lite.Hardware) board;
       De10_lite.Hardware.close board;
       report ~board:"DE10-Lite" ~backend:"hardware");
    (match
       De2_115.hardware
         toolchain
         (Board_tour_de2_115.Board_tour.create ?spec:None)
         ~project:"board_tour"
     with
     | None -> skip ~board:"DE2-115" "no board attached"
     | Some (Error error) -> fail ~board:"DE2-115" error
     | Some (Ok board) ->
       De2_115.suite (module De2_115.Hardware) board;
       De2_115.Hardware.close board;
       report ~board:"DE2-115" ~backend:"hardware")
;;
