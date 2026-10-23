(* A walk over the DE2-115's 2 MB SRAM: write a pattern to every word, read every word back
   and compare, and do it again with a different pattern, for as long as the board runs.

   - LEDR0 toggles at the end of each pass
   - LEDR1 lights on the first word that reads back wrong, and stays lit
   - HEX1:HEX0 count the passes, in hex
   - HEX5:HEX4 show how far through the memory the current pass is

   A pass writes and reads a million words at 4 cycles each, about 0.17 seconds at 50 MHz,
   so the pass count climbs about 6 a second. *)

open! Base
open Hardcaml
open Signal
open Quartzite
module Board = Design.Make (Quartzite_de2_115.De2_115)
module Sram = Quartzite_de2_115.Peripherals.Sram
open Board
module Walk = Memory_walk.Make (Sram)

let address_bits = 20

(* The word written at [address] in [pass]. Each address bit flips a different set of data
   bits, so a stuck or shorted address line reads back data from the wrong word. Every
   other pass is inverted, so every data bit is written as both 0 and 1. *)
let pattern ~address ~pass =
  let low = sel_bottom address 16 in
  let high = uresize (drop_bottom address 16) 16 in
  let mixed = low ^: sll high 11 ^: sll high 3 ^: sel_bottom (pass @: pass) 16 in
  mux2 (lsb pass) ~:mixed mixed
;;

(* [words] (default every word) is how much of the memory each pass covers. *)
let create ?(words = 1 lsl address_bits) (i : Signal.t I.t) =
  let domain = primary_domain i in
  let spec = Domain.reg_spec domain in
  let response = Sram.Response.Of_signal.wires () in
  let walk = Walk.create spec ~words ~pattern ~response in
  let response', pins = Sram.create domain walk.request ~dq:i.peripherals.sram in
  Sram.Response.Of_signal.assign response response';
  { empty_output with
    leds = uresize (concat_msb [ walk.failed; walk.toggle ]) num_leds
  ; seven_segment =
      Displays.of_alist
        (module Signal)
        ~count:num_seven_segment
        [ 0, Seven_segment.display_hex ~digits:2 walk.pass
        ; 4, Seven_segment.display_hex ~digits:2 (sel_top walk.address 8)
        ]
  }
  |> O.update_peripherals ~f:(fun p -> { p with sram = pins })
;;
