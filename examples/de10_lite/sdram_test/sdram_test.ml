(* A walk over the DE10-Lite's 64 MB SDRAM: write a pattern to every word, read every word
   back and compare, and do it again with a different pattern, for as long as the board
   runs.

   - LEDR0 toggles at the end of each pass
   - LEDR1 lights on the first word that reads back wrong, and stays lit
   - LEDR9 is lit once the SDRAM clock's PLL has locked
   - HEX1:HEX0 count the passes, in hex
   - HEX5:HEX4 show how far through the memory the current pass is

   [backend] picks the SDRAM controller: [`Native], the default, is the one in Hardcaml, and
   [`Intel] is Intel's IP. 'make compile BACKEND=intel' builds the second into build-intel.

   A pass writes and reads 32 million words, about 5 seconds at one word every 8 cycles of
   100 MHz. The memory is refreshed throughout, so a pass that reads back correctly after
   minutes of running shows the refresh keeps the data. *)

open! Base
open Hardcaml
open Signal
open Quartzite
module Board = Design.Make (Quartzite_de10_lite.De10_lite)
module Sdram = Quartzite_de10_lite.Peripherals.Sdram
open Board

let address_bits = Sdram.address_bits

(* The word written at [address] in [pass]. Each address bit flips a different set of data
   bits, so a stuck or shorted address line reads back data from the wrong word. Every
   other pass is inverted, so every data bit is written as both 0 and 1. *)
let pattern ~address ~pass =
  let low = sel_bottom address 16 in
  let high = uresize (drop_bottom address 16) 16 in
  let mixed = low ^: sll high 6 ^: srl high 4 ^: sel_bottom (pass @: pass) 16 in
  mux2 (lsb pass) ~:mixed mixed
;;

(* [words] (default every word) is how much of the memory each pass covers. A simulation
   passes fewer. *)
let create ?(words = 1 lsl address_bits) ?(backend = `Native) scope (i : Signal.t I.t) =
  let clocks =
    Quartzite_drivers.Sdram.Clock.create
      (module Device.Pll)
      scope
      ~reference:(primary_domain i)
  in
  let domain = Quartzite_drivers.Sdram.Clock.domain clocks in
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
  let response = Sdram.Response.Of_signal.wires () in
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
  let request =
    { Sdram.Request.valid = valid.value
    ; write = write.value
    ; address = address.value
    ; writedata = expected
    ; byteenable = ones 2
    }
  in
  let response', pins =
    match backend with
    | `Native -> Sdram.create clocks request ~dq:i.peripherals.sdram
    | `Intel ->
      Sdram.Intel.create
        ~family:Device.family
        ~device
        scope
        clocks
        request
        ~dq:i.peripherals.sdram
  in
  Sdram.Response.Of_signal.assign response response';
  let locked = ~:(domain.clear) in
  { empty_output with
    leds = concat_msb [ locked; zero (num_leds - 3); failed.value; toggle.value ]
  ; seven_segment =
      Displays.of_alist
        (module Signal)
        ~count:num_seven_segment
        [ 0, Seven_segment.display_hex ~digits:2 pass.value
        ; 4, Seven_segment.display_hex ~digits:2 (sel_top address.value 8)
        ]
  }
  |> O.update_peripherals ~f:(fun p -> { p with sdram = pins })
;;
