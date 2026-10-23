(* Simulates the board until the monitor on its VGA pins has one whole frame after the
   greeting is on the screen, and writes that frame here as frame_0000.ppm. *)

open! Core
open Vga_console_de2_115.Vga_console
open Board

let () =
  let sim = Sim.create create in
  let monitor = Vga.Sim.monitor timing in
  Sim.attach sim (fun o _ -> Vga.Sim.model monitor o.vga);
  Sim.release_reset sim;
  while Vga.Sim.num_frames monitor = 0 do
    Sim.cycles sim 1000
  done;
  Vga.Sim.write_ppm monitor ~dir:"."
;;
