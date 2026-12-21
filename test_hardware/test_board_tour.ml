(* The board tour's shared tests. In simulation and on whichever boards are attached.

   Run with [dune build @hardware]. For each board: the suite in [Shared] runs against
   [Board_sim]. Then, if a Quartus install and that board are found then the board tour is
   built with -hil, compiled, programmed, and the same suite runs against the board. A
   board that is not attached is skipped.

   The project goes in test_hardware/build/<board> in the source tree, where it survives
   between runs. Only the Quartus stages whose inputs changed run, and a board already
   running this build is not programmed again, so a second run without a change doesn't
   start Quartus' compile nor the programmer. *)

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
         let root =
           Option.value (Sys.getenv "DUNE_SOURCEROOT") ~default:(Sys_unix.getcwd ())
         in
         let dir = root ^/ "test_hardware" ^/ "build" ^/ B.sanitised_name in
         let (_ : Build_inputs.t), identity =
           Project.emit_hil
             (fun _scope i -> design i)
             ~dir
             ~project
             ~quartus_version:(Toolchain.version toolchain)
         in
         let from =
           match Toolchain.first_stale toolchain ~dir ~project with
           | Ok from -> from
           | Error error ->
             printf
               "%s: cannot tell which stages are stale, so running all of them: %s\n%!"
               B.name
               (Error.to_string_hum error);
             Some Synthesis
         in
         (match from with
          | None -> printf "%s: compile skipped, every stage is current\n%!" B.name
          | Some stage ->
            printf
              !"%s: compiling a HIL build in %s, from %{sexp: Toolchain.Stage.t}\n%!"
              B.name
              dir
              stage);
         let%bind (_ : Report.t) =
           Toolchain.compile_from ~on_output:ignore toolchain ~dir ~project ~from
         in
         let%map outcome =
           Hardware.program
             ~identity
             board
             ~sof:(dir ^/ "output_files" ^/ project ^ ".sof")
         in
         (match outcome with
          | `Programmed -> printf "%s: programmed\n%!" B.name
          | `Already_running ->
            printf "%s: programming skipped, the board already runs this build\n%!" B.name);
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
