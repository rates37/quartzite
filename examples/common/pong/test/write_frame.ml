(* Simulates the board until the monitor on its VGA pins has one whole frame, taken while
   the ball waits for the first serve. Writes it as frame.ppm, and the board's LEDs and
   displays as board.txt. *)

open! Core
open Pong
open Board

let () =
  let sim = Sim.create create in
  let monitor = Vga.Sim.monitor timing in
  Sim.attach sim (fun o _ -> Vga.Sim.model monitor o.vga);
  Sim.release_reset sim;
  while Vga.Sim.num_frames monitor = 0 do
    Sim.cycles sim 1000
  done;
  Out_channel.write_all "frame.ppm" ~data:(Vga.Sim.ppm monitor 0);
  Out_channel.write_all "board.txt" ~data:(Sim.to_string sim)
;;
