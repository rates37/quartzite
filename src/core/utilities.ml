(* utilities.ml *)
open! Core
open Hardcaml
open Signal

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
    let width = Int.ceil_log2 cycles in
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
