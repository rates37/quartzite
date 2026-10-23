open! Core
open Sram_test
open Board

let run ?(corrupt = false) ~words ~passes () =
  let sim = Sim.create_simple (create ~words) in
  let chip = Sram.Model.create ~clock_hz:50_000_000 () in
  Sim.attach sim (fun o i -> Sram.Model.model chip o.sram i.sram);
  if corrupt
  then
    (* Attached second, so it runs after the chip: bit 3 of every word read is stuck at
       1, as a shorted data line would make it. *)
    Sim.attach sim (fun _ i ->
      i.sram.dq := Hardcaml.Bits.(!(i.sram.dq) |: of_int ~width:16 0b1000));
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
  printf
    "%d passes over %d words in %d cycles: failed=%b, %d writes, %d reads\n"
    passes
    words
    !cycles
    (Sim.leds sim).(1)
    (Sram.Model.writes chip)
    (Sram.Model.reads chip)
;;

let%expect_test "two passes over the first 4096 words" =
  run ~words:4096 ~passes:2 ();
  [%expect
    {| 2 passes over 4096 words in 73800 cycles: failed=false, 8210 writes, 8192 reads |}]
;;

let%expect_test "a stuck data bit lights LEDR1" =
  run ~corrupt:true ~words:256 ~passes:1 ();
  [%expect
    {| 1 passes over 256 words in 2400 cycles: failed=true, 280 writes, 256 reads |}]
;;

(* About 9.4 million cycles, half a minute. *)
let%expect_test "one pass over every word" =
  run ~words:(1 lsl address_bits) ~passes:1 ();
  [%expect
    {| 1 passes over 1048576 words in 9437200 cycles: failed=false, 1048580 writes, 1048576 reads |}]
;;
