(* domain.ml *)
open! Core
open Hardcaml

type t =
  { clock : Signal.t
  ; clear : Signal.t
  ; spec : Clock.t
  }

let create ~clock ~clear ~spec = { clock; clear; spec }
let reg_spec t = Reg_spec.create () ~clock:t.clock ~clear:t.clear
let cycles_of_span t span = Clock.cycles_of_span t.spec span
let cycles_of_span_exn t span = Clock.cycles_of_span_exn t.spec span
