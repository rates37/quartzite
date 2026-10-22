(* A walk over the DE2-115's 128 MB SDRAM: write a pattern to every word, read every word
   back and compare, and do it again with a different pattern, for as long as the board
   runs.

   - LEDR0 toggles at the end of each pass
   - LEDR1 lights on the first word that reads back wrong, and stays lit
   - LEDR17 is lit once the SDRAM clock's PLL has locked
   - HEX1:HEX0 count the passes, in hex
   - HEX5:HEX4 show how far through the memory the current pass is

   A pass writes and reads 32 million words of 32 bits, about 5 seconds at one word every
   8 cycles of 100 MHz. The memory is refreshed throughout, so a pass that reads back
   correctly after minutes of running shows the refresh keeps the data. *)

open! Base
open Hardcaml
open Signal
open Quartzite
module Board = Design.Make (Quartzite_de2_115.De2_115)
module Sdram = Quartzite_de2_115.Peripherals.Sdram
open Board
module Walk = Memory_walk.Make (Sdram)

let address_bits = Sdram.address_bits

(* The word written at [address] in [pass]. Each address bit flips a different set of data
   bits, so a stuck or shorted address line reads back data from the wrong word. Every
   other pass is inverted, so every data bit is written as both 0 and 1. The data is 32
   bits, wider than the address, so the address is in the low bits and again, shifted, in
   the high ones. *)
let pattern ~address ~pass =
  let low = uresize address 32 in
  let mixed = low ^: sll low 7 ^: uresize (pass @: pass @: pass @: pass) 32 in
  mux2 (lsb pass) ~:mixed mixed
;;

(* [words] (default every word) is how much of the memory each pass covers. A simulation
   passes fewer. *)
let create ?(words = 1 lsl address_bits) scope (i : Signal.t I.t) =
  let clocks =
    Quartzite_drivers.Sdram.Clock.create
      (module Device.Pll)
      scope
      ~reference:(primary_domain i)
  in
  let domain = Quartzite_drivers.Sdram.Clock.domain clocks in
  let spec = Domain.reg_spec domain in
  let response = Sdram.Response.Of_signal.wires () in
  let walk = Walk.create spec ~words ~pattern ~response in
  let response', pins = Sdram.create clocks walk.request ~dq:i.peripherals.sdram in
  Sdram.Response.Of_signal.assign response response';
  let locked = ~:(domain.clear) in
  { empty_output with
    leds = concat_msb [ locked; zero (num_leds - 3); walk.failed; walk.toggle ]
  ; seven_segment =
      Displays.of_alist
        (module Signal)
        ~count:num_seven_segment
        [ 0, Seven_segment.display_hex ~digits:2 walk.pass
        ; 4, Seven_segment.display_hex ~digits:2 (sel_top walk.address 8)
        ]
  }
  |> O.update_peripherals ~f:(fun p -> { p with sdram = pins })
;;
