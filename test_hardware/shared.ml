(* Board tests written once against [Board_intf.Runtime], run against [Board_sim] and
   against a real board running a HIL build.

   Hardware runs the whole time, and each register access takes milliseconds, so every
   check sets the inputs, waits [settle], and then asserts on the settled outputs. None of
   them depends on a cycle-exact transition, as JTAG latency makes measuring this precisely
   impossible. *)

open! Core
open Quartzite

(* Long enough for a design that reacts within a few cycles. In simulation it is a few
   cycles at the slow clock that the tests build with. *)
let settle = Time_ns.Span.of_int_ms 50

let leds_as_int leds =
  Array.foldi leds ~init:0 ~f:(fun index acc on ->
    if on then acc lor (1 lsl index) else acc)
;;

let expect ~test ~what ~actual ~expected sexp_of =
  if not (Poly.equal actual expected)
  then
    raise_s
      [%message
        "Shared board test failed"
          (test : string)
          (what : string)
          ~actual:(sexp_of actual : Sexp.t)
          ~expected:(sexp_of expected : Sexp.t)]
;;

(* With the mirror mode selected, the LEDs show the switches. [pattern] must select that
   mode, e.g., SW0 down in the board tour example. *)
let switches_mirror
      (type a)
      (module R : Board_intf.Runtime with type t = a)
      (t : a)
      ~pattern
  =
  R.set_switches t pattern;
  R.elapse t settle;
  expect
    ~test:"switches_mirror"
    ~what:"leds"
    ~actual:(leds_as_int (R.leds t))
    ~expected:pattern
    [%sexp_of: int]
;;

(* Holding [key] blanks the LEDs, and releasing it brings them back. *)
let key_blanks_leds
      (type a)
      (module R : Board_intf.Runtime with type t = a)
      (t : a)
      ~key
      ~pattern
  =
  R.set_switches t pattern;
  R.press t key;
  R.elapse t settle;
  expect
    ~test:"key_blanks_leds"
    ~what:"leds while the key is held"
    ~actual:(leds_as_int (R.leds t))
    ~expected:0
    [%sexp_of: int];
  R.release t key;
  R.elapse t settle;
  expect
    ~test:"key_blanks_leds"
    ~what:"leds after the key is released"
    ~actual:(leds_as_int (R.leds t))
    ~expected:pattern
    [%sexp_of: int]
;;

(* The displays named in [expected] show those characters. *)
let displays_show
      (type a)
      (module R : Board_intf.Runtime with type t = a)
      (t : a)
      ~pattern
      ~expected
  =
  R.set_switches t pattern;
  R.elapse t settle;
  let displays = R.displays t in
  List.iter expected ~f:(fun (index, character) ->
    expect
      ~test:"displays_show"
      ~what:(sprintf "display %d" index)
      ~actual:displays.(index)
      ~expected:(Some character)
      [%sexp_of: char option])
;;

(* [reset] restarts the design and keeps the host's switch settings. [counter] names the
   two displays of a 1 Hz counter, high digit first. *)
let reset_restarts
      (type a)
      (module R : Board_intf.Runtime with type t = a)
      (t : a)
      ~counter:(high, low)
      ~pattern
  =
  let counter () =
    let displays = R.displays t in
    displays.(high), displays.(low)
  in
  R.set_switches t pattern;
  R.elapse t (Time_ns.Span.of_int_ms 1500);
  if [%equal: char option * char option] (counter ()) (Some '0', Some '0')
  then
    raise_s
      [%message
        "Shared board test failed"
          ~test:"reset_restarts"
          ~what:"the counter had not started before the reset"];
  R.reset t;
  R.elapse t settle;
  expect
    ~test:"reset_restarts"
    ~what:"counter after the reset"
    ~actual:(counter ())
    ~expected:(Some '0', Some '0')
    [%sexp_of: char option * char option];
  expect
    ~test:"reset_restarts"
    ~what:"leds after the reset, still mirroring the switches"
    ~actual:(leds_as_int (R.leds t))
    ~expected:pattern
    [%sexp_of: int]
;;

(* The board tour example, on a board with [num_switches] switches and [num_seven_segment]
   displays: SW0 down mirrors the switches onto the LEDs, the second key blanks them, the
   displays from the rightmost show the switches in hex, and the two leftmost count
   seconds from reset. The board must have at least two keys and four displays. *)
let board_tour
      (type a)
      (runtime : (module Board_intf.Runtime with type t = a))
      (t : a)
      ~num_switches
      ~num_seven_segment
  =
  (* SW0 is down, to select the mirror. *)
  let pattern = 0x2C9A4 land ((1 lsl num_switches) - 1) in
  let switch_digits = Int.min ((num_switches + 3) / 4) (num_seven_segment - 2) in
  let hex_digit index = (sprintf "%X" ((pattern lsr (4 * index)) land 0xF)).[0] in
  switches_mirror runtime t ~pattern;
  key_blanks_leds runtime t ~key:1 ~pattern;
  displays_show
    runtime
    t
    ~pattern
    ~expected:(List.init switch_digits ~f:(fun index -> index, hex_digit index));
  reset_restarts
    runtime
    t
    ~counter:(num_seven_segment - 1, num_seven_segment - 2)
    ~pattern
;;
