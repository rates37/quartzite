(* Simulates the board with SW3:SW0 up, 16 steps per frame, until the monitor on its VGA
   pins has four whole frames. Writes the last as frame.ppm, and the board's LEDs and
   displays as board.txt. *)

open! Core
open Vga_trails_de2_115.Vga_trails
open Board

let frames = 4

let () =
  let sim = Sim.create create in
  let monitor = Vga.Sim.monitor timing in
  Sim.attach sim (fun o _ -> Vga.Sim.model monitor o.vga);
  Sim.set_switches sim 0xf;
  Sim.release_reset sim;
  while Vga.Sim.num_frames monitor < frames do
    Sim.cycles sim 1000
  done;
  Out_channel.write_all "frame.ppm" ~data:(Vga.Sim.ppm monitor (frames - 1));
  Out_channel.write_all "board.txt" ~data:(Sim.to_ascii sim)
;;
