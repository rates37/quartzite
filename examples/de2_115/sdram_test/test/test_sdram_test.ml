open! Core
open Sdram_test_de2_115.Sdram_test
open Board

(* The board with the chip model on its SDRAM pins. A pass over all 32 million words is
   too long to simulate, so these walk the first [words]. *)
let run ~words ~passes =
  let sim = Sim.create (create ~words) in
  let chip = Sdram.Model.create ~clock_hz:100_000_000 () in
  Sim.attach sim (fun o i -> Sdram.Model.model chip o.sdram i.sdram);
  Sim.release_reset sim;
  let toggles = ref 0 in
  let last = ref false in
  let cycles = ref 0 in
  while !toggles < passes do
    Sim.cycles sim 100;
    cycles := !cycles + 100;
    let toggle = (Sim.leds sim).(0) in
    if Bool.( <> ) toggle !last then incr toggles;
    last := toggle
  done;
  let leds = Sim.leds sim in
  printf
    "%d passes over %d words in %d cycles: failed=%b locked=%b\n"
    passes
    words
    !cycles
    leds.(1)
    leds.(17);
  chip
;;

let%expect_test "two passes over the first 2048 words" =
  let chip = run ~words:2048 ~passes:2 in
  List.iter (Sdram.Model.commands chip) ~f:(fun (name, n) ->
    if not (String.equal name "NOP") then printf "  %-10s %d\n" name n);
  [%expect
    {|
    2 passes over 2048 words in 86300 cycles: failed=false locked=true
      ACTIVE     8203
      LOAD_MODE  1
      PRECHARGE  8203
      READ       4096
      REFRESH    96
      WRITE      4107
    |}]
;;

let%expect_test "a flipped data bit lights LEDR1" =
  let sim = Sim.create (create ~words:256) in
  let chip = Sdram.Model.create ~clock_hz:100_000_000 () in
  Sim.attach sim (fun o i -> Sdram.Model.model chip o.sdram i.sdram);
  (* Attached second, so it runs after the chip has driven the data pins: bit 3 of every
     word read is stuck at 1, as a shorted data line would make it. *)
  Sim.attach sim (fun _ i ->
    i.sdram.dq := Hardcaml.Bits.(!(i.sdram.dq) |: of_int ~width:32 0b1000));
  Sim.release_reset sim;
  Sim.cycles sim 30_000;
  printf "failed=%b\n" (Sim.leds sim).(1);
  [%expect {| failed=true |}]
;;
