(* A reaction timer and a stopwatch on the switches, keys, LEDs and displays. It runs on
   any supported board with at least one switch, two keys, one LED and four displays, and
   uses the four rightmost displays.

   SW0 down is the reaction timer:

   - Press the first key to start a round. The displays go blank
   - After a random wait of about 1 to 4 seconds, LED 0 lights. Press the first key as
     soon as you see it
   - The displays show your time in milliseconds, up to 9999
   - Pressing before the LED lights shows "Err"
   - The best time since the last reset shows while the second key is held, or "----"
     before the first round
   - Press the first key again for another round

   SW0 up is the stopwatch:

   - The first key starts and stops it, and LED 0 is lit while it runs
   - The second key stops it and sets it back to zero
   - The displays show seconds and hundredths, 00.00 to 99.99, and then start again from
     00.00

   Both modes count in decimal, one 4-bit digit per display, so nothing converts binary to
   decimal for the displays. Two such numbers of the same length compare in the same order
   as the values they show, which is how the best time is kept. *)

open! Base
open Hardcaml
open Signal
open Quartzite
module Board = Design.Make (Target.Board)
open Board

let digits = 4

let () =
  if num_switches < 1 || num_keys < 2 || num_leds < 1 || num_seven_segment < digits
  then
    raise_s
      [%message
        "The reaction timer needs a switch, two keys, an LED and four displays"
          (num_switches : int)
          (num_keys : int)
          (num_leds : int)
          (num_seven_segment : int)]
;;

(* Adds one to a number held as 4-bit decimal digits, least significant digit first. A
   digit at 9 goes to 0 and carries into the next. 9999 becomes 0000. *)
let decimal_increment value =
  let _, next_digits =
    List.fold_map (split_lsb ~part_width:4 value) ~init:vdd ~f:(fun carry digit ->
      let at_nine = digit ==:. 9 in
      carry &: at_nine, mux2 carry (mux2 at_nine (zero 4) (digit +:. 1)) digit)
  in
  concat_lsb next_digits
;;

let all_nines = 0x9999

(* A 16-bit linear feedback shift register, stepping every cycle. XNOR feedback, so the
   all-zero state the reset leaves it in is part of its sequence. Taps 16, 14, 13 and 11
   give the longest sequence, 65535 states. *)
let lfsr spec =
  reg_fb spec ~width:16 ~f:(fun state ->
    let feedback = ~:(state.:(15) ^: state.:(13) ^: state.:(12) ^: state.:(10)) in
    state.:[14, 0] @: feedback)
;;

module Reaction = struct
  module State = struct
    type t =
      | Idle
      | Waiting
      | Lit
      | Result
      | Too_early
    [@@deriving sexp_of, compare, enumerate]
  end

  type t =
    { state : State.t Always.State_machine.t
    ; time : Signal.t
    ; best : Signal.t
    ; has_best : Signal.t
    }

  (* [press] is one cycle per press of the first key, [millisecond] one cycle per ms. *)
  let create spec ~press ~millisecond ~random =
    let open Always in
    let state = State_machine.create (module State) spec in
    let time = Variable.reg spec ~width:(4 * digits) in
    let best = Variable.reg spec ~width:(4 * digits) in
    let has_best = Variable.reg spec ~width:1 in
    (* The wait in ms: 1000 plus three quarters of a 12-bit random number, so 1000 to
       4071. *)
    let wait_left = Variable.reg spec ~width:13 in
    let random_wait =
      let r = uresize random.:[11, 0] 14 in
      uresize (srl (r +: sll r 1) 2) 13 +:. 1000
    in
    let start_waiting = [ wait_left <-- random_wait; state.set_next Waiting ] in
    compile
      [ state.switch
          [ Idle, [ when_ press start_waiting ]
          ; ( Waiting
            , [ if_
                  press
                  [ state.set_next Too_early ]
                  [ when_
                      millisecond
                      [ if_
                          (wait_left.value ==:. 0)
                          [ time <-- zero (4 * digits); state.set_next Lit ]
                          [ wait_left <-- wait_left.value -:. 1 ]
                      ]
                  ]
              ] )
          ; ( Lit
            , [ when_
                  (millisecond &: (time.value <>:. all_nines))
                  [ time <-- decimal_increment time.value ]
              ; when_
                  press
                  [ state.set_next Result
                  ; when_
                      (~:(has_best.value) |: (time.value <: best.value))
                      [ best <-- time.value; has_best <-- vdd ]
                  ]
              ] )
          ; Result, [ when_ press start_waiting ]
          ; Too_early, [ when_ press start_waiting ]
          ]
      ];
    { state; time = time.value; best = best.value; has_best = has_best.value }
  ;;
end

module Stopwatch = struct
  type t =
    { running : Signal.t
    ; hundredths : Signal.t
    }

  let create spec ~start_stop ~reset ~hundredth =
    let running =
      reg_fb spec ~width:1 ~f:(fun running -> mux2 reset gnd (running ^: start_stop))
    in
    let hundredths =
      reg_fb spec ~width:(4 * digits) ~f:(fun count ->
        mux2
          reset
          (zero (4 * digits))
          (mux2 (running &: hundredth) (decimal_increment count) count))
    in
    { running; hundredths }
  ;;
end

let glyphs_of_pattern patterns =
  List.map patterns ~f:(Seven_segment.of_pattern (module Signal))
;;

(* Four glyphs, the rightmost first. *)
let blank = glyphs_of_pattern [ ""; ""; ""; "" ]
let err = glyphs_of_pattern [ "eg"; "eg"; "adefg"; "" ]
let dashes = glyphs_of_pattern [ "g"; "g"; "g"; "g" ]
let pick condition a b = List.map2_exn a b ~f:(Seven_segment.Of_signal.mux2 condition)

(* [spec] is the clock frequency the design is built for. The test builds it against a
   slower clock and simulates at that frequency, so a second is fewer cycles. *)
let create ?spec (i : Signal.t I.t) =
  let domain = primary_domain ?spec i in
  let reg_spec = Domain.reg_spec domain in
  let millisecond = Utilities.With_domain.strobe_hz ~domain ~hz:1000.0 in
  let hundredth = Utilities.With_domain.strobe_hz ~domain ~hz:100.0 in
  let first_key = Utilities.With_domain.key_pressed ~domain i.buttons.:(0) in
  let second_key = Utilities.With_domain.key_pressed ~domain i.buttons.:(1) in
  let second_key_held = Utilities.With_domain.debounce ~domain i.buttons.:(1) in
  let stopwatch_mode = i.switches.:(0) in
  let reaction =
    Reaction.create
      reg_spec
      ~press:(first_key &: ~:stopwatch_mode)
      ~millisecond
      ~random:(lfsr reg_spec)
  in
  let stopwatch =
    Stopwatch.create
      reg_spec
      ~start_stop:(first_key &: stopwatch_mode)
      ~reset:(second_key &: stopwatch_mode)
      ~hundredth
  in
  let reaction_glyphs =
    let time = Seven_segment.display_hex ~digits reaction.time in
    let best =
      pick reaction.has_best (Seven_segment.display_hex ~digits reaction.best) dashes
    in
    pick
      second_key_held
      best
      (pick
         (reaction.state.is Waiting)
         blank
         (pick (reaction.state.is Too_early) err time))
  in
  let stopwatch_glyphs =
    List.mapi
      (Seven_segment.display_hex ~digits stopwatch.hundredths)
      ~f:(fun index glyph ->
        if index = 2 then Seven_segment.with_decimal_point glyph vdd else glyph)
  in
  let lit = mux2 stopwatch_mode stopwatch.running (reaction.state.is Lit) in
  { empty_output with
    leds = uresize lit num_leds
  ; seven_segment =
      Displays.of_alist
        (module Signal)
        ~count:num_seven_segment
        [ 0, pick stopwatch_mode stopwatch_glyphs reaction_glyphs ]
  }
;;
