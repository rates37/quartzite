(* test_utilities.ml *)
open! Core
open Hardcaml
open Hardcaml.Signal
open Quartzite
module Attribute = Quartzite_max10.Attribute
module De10_lite = Quartzite_de10_lite.De10_lite
module Board = Design.Make (De10_lite)

(* Every helper with timing in it takes the clock it runs against, so a test picks a
   frequency that makes the numbers small. At 1 kHz the 5 ms debounce window is five
   cycles and the whole suite runs in a few hundred. *)
let slow_clock = { Board.primary_clock with frequency_hz = 1_000 }

(* Runs a one-bit-in, one-bit-out helper over a string of stimulus, where '_' is low and
   '#' is high, and returns the output drawn the same way. Reading the two lines against
   each other is the test. *)
let run circuit stimulus =
  let clock = input "clock" 1 in
  let clear = input "clear" 1 in
  let d = input "d" 1 in
  let circuit =
    Circuit.create_exn ~name:"probe" [ output "q" (circuit ~clock ~clear d) ]
  in
  let sim = Cyclesim.create circuit in
  let d_port = Cyclesim.in_port sim "d" in
  (* [Before] is the output with this cycle's input applied and before the clock edge,
     which is the value a waveform shows against the cycle. Reading [After] would show a
     combinational output already updated by the edge. *)
  let q_port = Cyclesim.out_port ~clock_edge:Before sim "q" in
  String.map stimulus ~f:(fun level ->
    d_port := if Char.equal level '#' then Bits.vdd else Bits.gnd;
    Cyclesim.cycle sim;
    if Bits.to_int !q_port = 1 then '#' else '_')
;;

(* Every raising case below returns a signal when it does not raise. *)
let show_raise f =
  match f () with
  | (_ : Signal.t) -> print_endline "did not raise"
  | exception exn -> print_s [%sexp (exn : exn)]
;;

let show circuit stimulus = printf "in  %s\nout %s\n" stimulus (run circuit stimulus)

let%expect_test "debounce passes a level that holds and absorbs one that does not" =
  (* Five cycles of chatter, then a settled high. The output goes high five cycles after
     the last transition, and the chatter before it produces nothing. *)
  show
    (fun ~clock ~clear d -> Utilities.debounce ~clock_spec:slow_clock ~clock ~clear d)
    "__#_#_#_##################____#_#_____________";
  [%expect
    {|
    in  __#_#_#_##################____#_#_____________
    out ______________#########################_______
    |}]
;;

let%expect_test "a longer window rejects a longer disturbance" =
  let window = Time_ns.Span.of_ms 10.0 in
  show
    (fun ~clock ~clear d ->
       Utilities.debounce ~window ~clock_spec:slow_clock ~clock ~clear d)
    "____########____########################";
  [%expect
    {|
    in  ____########____########################
    out ___________________________#############
    |}]
;;

let%expect_test "edge detectors" =
  show Utilities.rising_edge "__##__####___#_";
  [%expect
    {|
    in  __##__####___#_
    out __#___#______#_
    |}];
  show Utilities.falling_edge "__##__####___#_";
  [%expect
    {|
    in  __##__####___#_
    out ____#_____#___#
    |}]
;;

let%expect_test "key_pressed is one pulse per settled press" =
  show
    (fun ~clock ~clear d -> Utilities.key_pressed ~clock_spec:slow_clock ~clock ~clear d)
    "__#_#_#_##############_#_#____________________";
  [%expect
    {|
    in  __#_#_#_##############_#_#____________________
    out ______________#_______________________________
    |}]
;;

let%expect_test "pulse_stretcher holds a one-cycle event" =
  let span = Time_ns.Span.of_ms 6.0 in
  show
    (fun ~clock ~clear d ->
       Utilities.pulse_stretcher ~span ~clock_spec:slow_clock ~clock ~clear d)
    "__#_______#__#________";
  [%expect
    {|
    in  __#_______#__#________
    out ___######__#########__
    |}]
;;

let%expect_test "pwm holds its output high for [duty] cycles of every period" =
  let bits = 4 in
  let clock = input "clock" 1 in
  let clear = input "clear" 1 in
  let duty = input "duty" bits in
  let circuit =
    Circuit.create_exn
      ~name:"probe"
      [ output "q" (Utilities.pwm ~clock ~clear ~bits ~duty) ]
  in
  let sim = Cyclesim.create circuit in
  let duty_port = Cyclesim.in_port sim "duty" in
  let q_port = Cyclesim.out_port ~clock_edge:Before sim "q" in
  List.iter [ 0; 1; 4; 8; 15 ] ~f:(fun value ->
    duty_port := Bits.of_int ~width:bits value;
    let high =
      List.count
        (List.init (1 lsl bits) ~f:Fn.id)
        ~f:(fun _ ->
          Cyclesim.cycle sim;
          Bits.to_int !q_port = 1)
    in
    printf
      "duty %2d/%d -> high for %2d of %d cycles\n"
      value
      (1 lsl bits)
      high
      (1 lsl bits));
  [%expect
    {|
    duty  0/16 -> high for  0 of 16 cycles
    duty  1/16 -> high for  1 of 16 cycles
    duty  4/16 -> high for  4 of 16 cycles
    duty  8/16 -> high for  8 of 16 cycles
    duty 15/16 -> high for 15 of 16 cycles
    |}]
;;

let%expect_test "pwm on a duty of the wrong width" =
  show_raise (fun () ->
    Utilities.pwm
      ~clock:(input "clock" 1)
      ~clear:(input "clear" 1)
      ~bits:8
      ~duty:(input "duty" 4));
  [%expect
    {|
    ("[pwm] duty cycle is the wrong width" (duty 4) (bits 8)
     (hint "[bits] sets the period, so [duty] has to be that wide"))
    |}]
;;

(* Two registers with no logic between them, each carrying [preserve] and [dont_merge].
   Synthesis merging them would leave one register and no synchroniser, with nothing in
   the fit report to say so. *)
let%expect_test "the synchroniser in the generated Verilog" =
  let q =
    Utilities.synchronizer (module Attribute) ~clock:(input "clock" 1) (input "d" 1)
  in
  Rtl.print Verilog (Circuit.create_exn ~name:"probe" [ output "q" q ]);
  [%expect
    {|
    module probe (
        clock,
        d,
        q
    );

        input clock;
        input d;
        output q;

        wire _9;
        wire vdd;
        (* dont_merge=1,preserve=1 *)
        reg sync_0;
        (* dont_merge=1,preserve=1 *)
        reg sync_1;
        assign _9 = 1'b0;
        assign vdd = 1'b1;
        always @(posedge clock) begin
            sync_0 <= d;
        end
        always @(posedge clock) begin
            sync_1 <= sync_0;
        end
        assign q = sync_1;

    endmodule
    |}]
;;

let%expect_test "synchronising a bus is refused" =
  show_raise (fun () ->
    Utilities.synchronizer (module Attribute) ~clock:(input "clock" 1) (input "bus" 8));
  [%expect
    {|
    ("[synchronizer] takes one bit" (got 8)
     (hint
      "synchronise a bus with [Hardcaml.Async_fifo]; split it with [bits_lsb] only if the bits are unrelated"))
    |}]
;;

let%expect_test "a synchroniser needs two stages" =
  show_raise (fun () ->
    Utilities.synchronizer
      (module Attribute)
      ~stages:1
      ~clock:(input "clock" 1)
      (input "d" 1));
  [%expect
    {| ("[synchronizer] needs at least two stages to absorb a metastable sample" 1) |}]
;;

(* The rest of this file is the whole-board test: a design that counts presses of KEY0 on
   its LEDs, simulated against a key that bounces the way a real one does. *)

let press_counter ~clock_spec (i : Signal.t Board.I.t) =
  let spec = Reg_spec.create () ~clock:i.clock ~clear:i.clear in
  let pressed =
    Utilities.key_pressed ~clock_spec ~clock:i.clock ~clear:i.clear i.buttons.:(0)
  in
  { Board.empty_output with
    leds = reg_fb spec ~enable:pressed ~width:Board.num_leds ~f:(fun c -> c +:. 1)
  }
;;

(* The same design with the debouncer taken out, which is the negative control: it counts
   every edge of the chatter. *)
let undebounced_press_counter (i : Signal.t Board.I.t) =
  let spec = Reg_spec.create () ~clock:i.clock ~clear:i.clear in
  let pressed = Utilities.rising_edge ~clock:i.clock ~clear:i.clear i.buttons.:(0) in
  { Board.empty_output with
    leds = reg_fb spec ~enable:pressed ~width:Board.num_leds ~f:(fun c -> c +:. 1)
  }
;;

let count sim =
  Array.foldi (Board.Sim.leds sim) ~init:0 ~f:(fun index total on ->
    if on then total lor (1 lsl index) else total)
;;

(* One press: the contact chatters for the debounce window, holds down for 20 ms, chatters
   again on the way up, and is left alone for 20 ms. *)
let press_and_release sim =
  let bounce = Utilities.default_debounce_window in
  let settled = Time_ns.Span.of_ms 20.0 in
  Board.Sim.press sim ~bounce 0;
  Board.Sim.elapse sim settled;
  Board.Sim.release sim ~bounce 0;
  Board.Sim.elapse sim settled
;;

let%expect_test
    "a bouncing key counts once per press, and once per press without the debouncer \
     would be luck"
  =
  let run_design design =
    let sim = Board.Sim.create_simple ~clock:slow_clock design in
    Board.Sim.release_reset sim;
    for press = 1 to 3 do
      press_and_release sim;
      printf "after press %d the design counted %d\n" press (count sim)
    done
  in
  print_endline "with Utilities.key_pressed:";
  run_design (fun i -> press_counter ~clock_spec:slow_clock i);
  print_endline "with a bare edge detector on the pin:";
  run_design undebounced_press_counter;
  [%expect
    {|
    with Utilities.key_pressed:
    after press 1 the design counted 1
    after press 2 the design counted 2
    after press 3 the design counted 3
    with a bare edge detector on the pin:
    after press 1 the design counted 9
    after press 2 the design counted 18
    after press 3 the design counted 27
    |}]
;;
