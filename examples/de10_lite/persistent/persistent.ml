(* A value that survives a power cycle stored in the MAX 10's user flash.

   - KEY0 saves the value on switches, SW9 to SW0
   - KEY1 erases every saved value
   - HEX2:HEX0 show the last saved value in hex, or dashes with nothing saved
   - HEX5:HEX3 count the words used since the last erase up to 999
   - LEDR9 is on after a write or an erase failed
   - LEDR8 is on while there is no room for another save

   Flash wears out with each erase and a word can only be written once per erase. So the
   saves form a log: each one goes in the next unused word of the first sector, and the
   last one is the current value. One erase then covers 8192 saves. At power-up the design
   reads words from the start until it finds an unused one.

   Each word holds the value and its complement. *)

open! Base
open Hardcaml
open Signal
open Quartzite
module De10_lite = Quartzite_de10_lite.De10_lite
module Board = Design.Make (De10_lite)
module Ufm = De10_lite.Device.Ufm
open Board

let sector = 0
let sector_words = List.nth_exn Ufm.sector_bits sector / Ufm.data_bits
let half_bits = Ufm.data_bits / 2

let encode value =
  let half = uresize value half_bits in
  ~:half @: half
;;

let is_unused word = word ==: ones Ufm.data_bits
let is_saved word = sel_top word half_bits ==: ~:(sel_bottom word half_bits)

module State = struct
  type t =
    | Scan
    | Scan_wait
    | Ready
    | Save
    | Save_wait
    | Erase
    | Erase_wait
  [@@deriving sexp_of, compare, enumerate]
end

(* [words] is how much of the sector the log uses. A test makes it small to fill it. [spec]
   and [contents] are also for a test: a slower clock, and what the flash starts with. *)
let create ?spec ?contents ?(words = sector_words) scope (i : Signal.t I.t) =
  let domain = primary_domain ?spec i in
  let reg_spec = Domain.reg_spec domain in
  let save_pressed = Utilities.With_domain.key_pressed ~domain i.buttons.:(0) in
  let erase_pressed = Utilities.With_domain.key_pressed ~domain i.buttons.:(1) in
  let state = Always.State_machine.create (module State) reg_spec ~enable:vdd in
  (* The words used. One bit wider than an index into them, for a full log. *)
  let used = Always.Variable.reg reg_spec ~width:(Int.ceil_log2 (words + 1)) in
  let saved = Always.Variable.reg reg_spec ~width:num_switches in
  let anything_saved = Always.Variable.reg reg_spec ~width:1 in
  let to_save = Always.Variable.reg reg_spec ~width:num_switches in
  let failed = Always.Variable.reg reg_spec ~width:1 in
  let full = used.value ==:. words in
  let flash =
    Ufm.create
      ?contents
      scope
      ~device:De10_lite.device
      ~domain
      { Ufm.I.address = uresize used.value Ufm.address_bits
      ; read = state.is Scan &: ~:full
      ; write = state.is Save
      ; writedata = encode to_save.value
      ; erase = state.is Erase
      ; erase_sector = of_int ~width:Ufm.erase_sector_bits sector
      }
  in
  Always.(
    compile
      [ state.switch
          [ ( Scan
            , [ if_
                  full
                  [ state.set_next Ready ]
                  [ when_ flash.ready [ state.set_next Scan_wait ] ]
              ] )
          ; ( Scan_wait
            , [ when_
                  flash.readdata_valid
                  [ if_
                      (is_unused flash.readdata)
                      [ state.set_next Ready ]
                      [ used <-- used.value +:. 1
                      ; when_
                          (is_saved flash.readdata)
                          [ saved <-- sel_bottom flash.readdata num_switches
                          ; anything_saved <-- vdd
                          ]
                      ; state.set_next Scan
                      ]
                  ]
              ] )
          ; ( Ready
            , [ to_save <-- i.switches
              ; if_
                  erase_pressed
                  [ state.set_next Erase ]
                  [ when_ (save_pressed &: ~:full) [ state.set_next Save ] ]
              ] )
          ; Save, [ when_ flash.ready [ state.set_next Save_wait ] ]
          ; ( Save_wait
            , [ when_
                  flash.finished
                  [ (* A word that failed is used up as well. *)
                    used <-- used.value +:. 1
                  ; failed <-- flash.failed
                  ; when_
                      ~:(flash.failed)
                      [ saved <-- to_save.value; anything_saved <-- vdd ]
                  ; state.set_next Ready
                  ]
              ] )
          ; Erase, [ when_ flash.ready [ state.set_next Erase_wait ] ]
          ; ( Erase_wait
            , [ when_
                  flash.finished
                  [ failed <-- flash.failed
                  ; when_ ~:(flash.failed) [ used <--. 0; anything_saved <-- gnd ]
                  ; state.set_next Ready
                  ]
              ] )
          ]
      ]);
  let value_digits =
    let dash = Seven_segment.of_pattern (module Signal) "g" in
    List.map (Seven_segment.display_hex ~digits:3 saved.value) ~f:(fun digit ->
      Seven_segment.map2 digit dash ~f:(mux2 anything_saved.value))
  in
  { empty_output with
    leds = concat_msb [ failed.value; full; zero (num_leds - 2) ]
  ; seven_segment =
      Displays.of_alist
        (module Signal)
        ~count:num_seven_segment
        [ 0, value_digits; 3, Seven_segment.display_decimal ~digits:3 used.value ]
  }
;;
