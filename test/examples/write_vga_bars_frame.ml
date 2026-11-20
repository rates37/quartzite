(* Simulates the vga_bars example on the board named on the command line until the monitor
   on its VGA pins has one whole frame, and writes that frame as frame_0000.ppm in the
   current directory. *)

open! Core

let de10_lite () =
  let open Vga_bars_de10_lite.Vga_bars in
  let open Board in
  let sim = Sim.create create in
  let monitor = Vga.Sim.monitor timing in
  Sim.attach sim (fun o _ -> Vga.Sim.model monitor o.vga);
  Sim.release_reset sim;
  while Vga.Sim.num_frames monitor = 0 do
    Sim.cycles sim 1000
  done;
  Vga.Sim.write_ppm monitor ~dir:"."
;;

let de2_115 () =
  let open Vga_bars_de2_115.Vga_bars in
  let open Board in
  let sim = Sim.create create in
  let monitor = Vga.Sim.monitor timing in
  Sim.attach sim (fun o _ -> Vga.Sim.model monitor o.vga);
  Sim.release_reset sim;
  while Vga.Sim.num_frames monitor = 0 do
    Sim.cycles sim 1000
  done;
  Vga.Sim.write_ppm monitor ~dir:"."
;;

let () =
  match Sys.get_argv () with
  | [| _; "de10_lite" |] -> de10_lite ()
  | [| _; "de2_115" |] -> de2_115 ()
  | _ -> failwith "usage: write_vga_bars_frame.exe (de10_lite | de2_115)"
;;
