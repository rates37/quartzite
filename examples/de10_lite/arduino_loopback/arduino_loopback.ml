(* Checks the DE10-Lite's Arduino header with nothing but jumper wires between its pins.

   The design drives one pin at a time, low and then high, while the other 15 float with
   the FPGA's weak pull-ups on. A floating pin reads high, so a pin that reads low and
   then high has followed the driven pin: a wire joins the two. Each pin is driven in turn
   and a scan of all 16 takes about 0.7 ms.

   A pin passes once it has done both jobs: driven a pin that followed it, and followed a
   pin that drove it. One wire between two pins passes both. Moving the wire to the next
   pair keeps the earlier pins passed, so one wire can check the whole header.

   - HEX5 and HEX3 show a pair the last scan found, as hex digits 0 to F, with a dash on
     HEX4 between them. Both show a dash when the last scan found no wire.
   - HEX1:HEX0 count the pins that have passed, in decimal, up to 16.
   - With SW0 down, LEDR0 to LEDR9 light for pins 0 to 9 passed. With SW0 up, LEDR0 to
     LEDR5 light for pins 10 to 15, and LEDR9 shows the header's reset line. *)

open! Base
open Hardcaml
open Signal
open Quartzite
module Board = Design.Make (Quartzite_de10_lite.De10_lite)
module Arduino = Quartzite_de10_lite.Peripherals.Arduino
open Board

let num_pins = Arduino.num_pins

(* Cycles each pin is driven low, and then high. 20 us at 50 MHz, long enough for a weak
   pull-up to bring a released pin back high. *)
let phase_cycles = 1024
let dash = Seven_segment.of_pattern (module Signal) "g"

(* [count] (0 to 16) as two decimal digits, ones first as [Displays.of_alist] places them
   from the lowest display up. *)
let decimal count =
  let tens = count >=:. 10 in
  let ones = mux2 tens (count -:. 10) count in
  [ Seven_segment.of_hex_nibble (sel_bottom ones 4)
  ; Seven_segment.of_hex_nibble (uresize tens 4)
  ]
;;

let create ?(phase_cycles = phase_cycles) (i : Signal.t I.t) =
  let domain = primary_domain i in
  let spec = Domain.reg_spec domain in
  List.iter (List.init num_pins ~f:Arduino.Pin.of_index) ~f:Arduino.weak_pull_up;
  (* Each pin is unrelated to the others, so each gets its own synchronizer. *)
  let levels =
    bits_lsb i.peripherals.arduino.i
    |> List.map ~f:(Utilities.synchronizer (module Device.Attribute) ~clock:i.clock)
    |> concat_lsb
  in
  let open Always in
  let pin = Variable.reg spec ~width:4 in
  let high = Variable.reg spec ~width:1 in
  let timer = Variable.reg spec ~width:(num_bits_to_represent (phase_cycles - 1)) in
  let low_readers = Variable.reg spec ~width:num_pins in
  let drove = Variable.reg spec ~width:num_pins in
  let followed = Variable.reg spec ~width:num_pins in
  let found = Variable.reg spec ~width:1 in
  let pair = Variable.reg spec ~width:8 in
  let shown = Variable.reg spec ~width:1 in
  let shown_pair = Variable.reg spec ~width:8 in
  let driven = binary_to_onehot pin.value in
  let followers = low_readers.value &: levels &: ~:driven in
  let first_follower = sel_bottom (trailing_zeros followers) 4 in
  compile
    [ timer <-- timer.value +:. 1
    ; when_
        (timer.value ==:. phase_cycles - 1)
        [ timer <--. 0
        ; if_
            ~:(high.value)
            [ low_readers <-- ~:levels; high <-- vdd ]
            [ high <-- gnd
            ; pin <-- pin.value +:. 1
            ; when_
                (followers <>:. 0)
                [ drove <-- (drove.value |: driven)
                ; followed <-- (followed.value |: followers)
                ; when_
                    ~:(found.value)
                    [ found <-- vdd; pair <-- pin.value @: first_follower ]
                ]
            ; when_
                (pin.value ==:. num_pins - 1)
                [ (* The end of a scan: show what it found, and start the next afresh. *)
                  shown <-- (found.value |: (followers <>:. 0))
                ; shown_pair <-- mux2 found.value pair.value (pin.value @: first_follower)
                ; found <-- gnd
                ]
            ]
        ]
    ];
  let passed = drove.value &: followed.value in
  let count = uresize (popcount passed) 5 in
  let pin_digit nibble =
    Seven_segment.Of_signal.mux2 shown.value (Seven_segment.of_hex_nibble nibble) dash
  in
  let leds =
    mux2
      (lsb i.switches)
      (i.peripherals.arduino_reset_n @: zero 3 @: sel_top passed 6)
      (sel_bottom passed 10)
  in
  { empty_output with
    leds
  ; seven_segment =
      Displays.of_alist
        (module Signal)
        ~count:num_seven_segment
        [ 0, decimal count
        ; ( 3
          , [ pin_digit (sel_bottom shown_pair.value 4)
            ; dash
            ; pin_digit (sel_top shown_pair.value 4)
            ] )
        ]
  }
  |> O.update_peripherals ~f:(fun p ->
    { p with
      arduino = { Arduino.O.o = mux2 high.value driven (zero num_pins); oe = driven }
    })
;;
