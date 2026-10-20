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
  let open Always in
  let address = Variable.reg spec ~width:address_bits in
  let pass = Variable.reg spec ~width:8 in
  let failed = Variable.reg spec ~width:1 in
  let toggle = Variable.reg spec ~width:1 in
  let valid = Variable.wire ~default:gnd in
  let write = Variable.wire ~default:gnd in
  let module State = struct
    type t =
      | Writing
      | Reading
      | Awaiting
    [@@deriving sexp_of, compare, enumerate]
  end
  in
  let state = State_machine.create (module State) spec in
  let response = Sram.Response.Of_signal.wires () in
  let last = address.value ==:. words - 1 in
  let expected = pattern ~address:address.value ~pass:pass.value in
  compile
    [ state.switch
        [ ( Writing
          , [ valid <-- vdd
            ; write <-- vdd
            ; when_
                response.ready
                [ address <-- address.value +:. 1
                ; when_ last [ address <--. 0; state.set_next Reading ]
                ]
            ] )
        ; Reading, [ valid <-- vdd; when_ response.ready [ state.set_next Awaiting ] ]
        ; ( Awaiting
          , [ when_
                response.readdatavalid
                [ when_ (response.readdata <>: expected) [ failed <-- vdd ]
                ; address <-- address.value +:. 1
                ; state.set_next Reading
                ; when_
                    last
                    [ address <--. 0
                    ; pass <-- pass.value +:. 1
                    ; toggle <-- ~:(toggle.value)
                    ; state.set_next Writing
                    ]
                ]
            ] )
        ]
    ];
  let response', pins =
    Sram.create
      domain
      { Sram.Request.valid = valid.value
      ; write = write.value
      ; address = address.value
      ; writedata = expected
      ; byteenable = ones 2
      }
      ~dq:i.peripherals.sram
  in
  Sram.Response.Of_signal.assign response response';
  { empty_output with
    leds = uresize (concat_msb [ failed.value; toggle.value ]) num_leds
  ; seven_segment =
      Displays.of_alist
        (module Signal)
        ~count:num_seven_segment
        [ 0, Seven_segment.display_hex ~digits:2 pass.value
        ; 4, Seven_segment.display_hex ~digits:2 (sel_top address.value 8)
        ]
  }
  |> O.update_peripherals ~f:(fun p -> { p with sram = pins })
;;
