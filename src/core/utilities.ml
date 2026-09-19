(* utilities.ml *)
open! Core
open Hardcaml
open Signal

(* The tactile switches on boards settle within a few milliseconds of being pressed.
   Five is at the short end of that range, long enough to cover the chatter and short
   enough that a press and the release after it are never merged. [Board_sim.press] uses
   the same number for the bounce it generates, so the test and the circuit it tests
   cannot drift. *)
let default_debounce_window = Time_ns.Span.of_ms 5.0

(* Below about 50 ms a flash reads as a dimmer LED instead of as an event. *)
let default_pulse_span = Time_ns.Span.of_ms 50.0

(* Enough bits to hold [cycles - 1]. [ceil_log2 1] is 0 and there is no zero-width
   signal, hence the floor. *)
let counter_width cycles = Int.max 1 (Int.ceil_log2 cycles)

let free_running_counter ~clock ~clear ~enable ~width =
  let spec = Reg_spec.create () ~clock ~clear in
  reg_fb spec ~enable ~width ~f:(fun count -> count +:. 1)
;;

let strobe ~clock ~clear ~cycles =
  if cycles < 1
  then
    raise_s [%message "[strobe] needs a period of at least one cycle" ~_:(cycles : int)];
  if cycles = 1
  then vdd
  else (
    let width = counter_width cycles in
    let spec = Reg_spec.create () ~clock ~clear in
    let count =
      reg_fb spec ~enable:vdd ~width ~f:(fun count ->
        mux2 (count ==:. cycles - 1) (zero width) (count +:. 1))
    in
    count ==:. cycles - 1)
;;

let strobe_hz ~clock_spec ~clock ~clear ~hz =
  let period = Time_ns.Span.of_sec (1.0 /. hz) in
  strobe ~clock ~clear ~cycles:(Clock.cycles_of_span_exn clock_spec period)
;;

let debounce ?(window = default_debounce_window) ~clock_spec ~clock ~clear input =
  let cycles = Clock.cycles_of_span_exn clock_spec window in
  let spec = Reg_spec.create () ~clock ~clear in
  if cycles <= 1
  then reg spec input
  else (
    let width = counter_width cycles in
    let sampled = reg spec input in
    let changed = input <>: sampled in
    (* Counts how long the input has held its current value, saturating at the window so
       that the output keeps following a level that stays put. Any change restarts it. *)
    let held =
      reg_fb spec ~enable:vdd ~width ~f:(fun count ->
        mux2 changed (zero width) (mux2 (count ==:. cycles - 1) count (count +:. 1)))
    in
    reg spec ~enable:(held ==:. cycles - 1) sampled)
;;

let rising_edge ~clock ~clear input =
  let spec = Reg_spec.create () ~clock ~clear in
  input &: ~:(reg spec input)
;;

let falling_edge ~clock ~clear input =
  let spec = Reg_spec.create () ~clock ~clear in
  ~:input &: reg spec input
;;

let key_pressed ?window ~clock_spec ~clock ~clear key =
  rising_edge ~clock ~clear (debounce ?window ~clock_spec ~clock ~clear key)
;;

let pulse_stretcher ?(span = default_pulse_span) ~clock_spec ~clock ~clear input =
  let cycles = Clock.cycles_of_span_exn clock_spec span in
  let spec = Reg_spec.create () ~clock ~clear in
  if cycles <= 1
  then reg spec input
  else (
    (* The counter holds [cycles] itself, not [cycles - 1], so it needs one more code
       point than the debounce counter does. *)
    let width = counter_width (cycles + 1) in
    let remaining =
      reg_fb spec ~enable:vdd ~width ~f:(fun count ->
        mux2 input (of_int ~width cycles) (mux2 (count ==:. 0) count (count -:. 1)))
    in
    remaining <>:. 0)
;;

let pwm ~clock ~clear ~bits ~duty =
  if bits < 1 then raise_s [%message "[pwm] needs at least one bit" ~_:(bits : int)];
  if width duty <> bits
  then
    raise_s
      [%message
        "[pwm] duty cycle is the wrong width"
          ~duty:(width duty : int)
          ~(bits : int)
          ~hint:"[bits] sets the period, so [duty] has to be that wide"];
  let count = free_running_counter ~clock ~clear ~enable:vdd ~width:bits in
  count <: duty
;;

let register_chain (module A : Attribute_intf.S) ~spec ~name ~stages input =
  let attributes = A.[ preserve true; dont_merge true ] in
  List.init stages ~f:Fn.id
  |> List.fold ~init:input ~f:(fun previous stage ->
    A.apply attributes (reg spec previous -- Printf.sprintf "%s_%d" name stage))
;;

let synchronizer ?(stages = 2) (module A : Attribute_intf.S) ~clock input =
  if width input <> 1
  then
    raise_s
      [%message
        "[synchronizer] takes one bit"
          ~got:(width input : int)
          ~hint:
            "synchronise a bus with [Hardcaml.Async_fifo]; split it with [bits_lsb] only \
             if the bits are unrelated"];
  if stages < 2
  then
    raise_s
      [%message
        "[synchronizer] needs at least two stages to absorb a metastable sample"
          ~_:(stages : int)];
  (* No clear. A register held in reset samples nothing, and the chain has to keep
     running to resolve a metastable sample whatever the destination domain is doing. *)
  let spec = Reg_spec.create () ~clock in
  register_chain (module A) ~spec ~name:"sync" ~stages input
;;

module With_domain = struct
  let free_running_counter ~(domain : Domain.t) ~enable ~width =
    free_running_counter ~clock:domain.clock ~clear:domain.clear ~enable ~width
  ;;

  let strobe ~(domain : Domain.t) ~cycles =
    strobe ~clock:domain.clock ~clear:domain.clear ~cycles
  ;;

  let strobe_hz ~(domain : Domain.t) ~hz =
    strobe_hz ~clock_spec:domain.spec ~clock:domain.clock ~clear:domain.clear ~hz
  ;;

  let debounce ?window ~(domain : Domain.t) input =
    debounce ?window ~clock_spec:domain.spec ~clock:domain.clock ~clear:domain.clear input
  ;;

  let rising_edge ~(domain : Domain.t) input =
    rising_edge ~clock:domain.clock ~clear:domain.clear input
  ;;

  let falling_edge ~(domain : Domain.t) input =
    falling_edge ~clock:domain.clock ~clear:domain.clear input
  ;;

  let key_pressed ?window ~(domain : Domain.t) key =
    key_pressed
      ?window
      ~clock_spec:domain.spec
      ~clock:domain.clock
      ~clear:domain.clear
      key
  ;;

  let pulse_stretcher ?span ~(domain : Domain.t) input =
    pulse_stretcher
      ?span
      ~clock_spec:domain.spec
      ~clock:domain.clock
      ~clear:domain.clear
      input
  ;;

  let pwm ~(domain : Domain.t) ~bits ~duty =
    pwm ~clock:domain.clock ~clear:domain.clear ~bits ~duty
  ;;

  let synchronizer ?stages attribute ~(domain : Domain.t) input =
    synchronizer ?stages attribute ~clock:domain.clock input
  ;;
end
