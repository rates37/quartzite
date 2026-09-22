open! Base
open Hardcaml
open Signal
open Quartzite
module Board = Design.Make (Quartzite_de10_lite.De10_lite)
open Board

let count_bits = 4

module Ports = struct
  module I = struct
    type 'a t = { data : 'a [@bits num_switches] } [@@deriving hardcaml]
  end

  module O = struct
    type 'a t = { count : 'a [@bits count_bits] } [@@deriving hardcaml]
  end
end

let verilog_source = "examples/de10_lite/popcount/popcount.v"

module Verilog_popcount = External_rtl.Make (struct
    let entity = "popcount"
    let sources = [ External_rtl.Source.file verilog_source ]

    module I = Ports.I
    module O = Ports.O
  end)

let count_ones (i : Signal.t Ports.I.t) =
  { Ports.O.count = uresize (popcount i.data) count_bits }
;;

let create scope (i : Signal.t I.t) =
  let { Ports.O.count } =
    Verilog_popcount.create
      ~instance:"switch_popcount"
      ~parameters:[ Parameter.create ~name:"WIDTH" ~value:(Int num_switches) ]
      ~simulation_model:count_ones
      scope
      { Ports.I.data = i.switches }
  in
  { empty_output with
    leds = concat_lsb (List.init num_leds ~f:(fun index -> count >:. index))
  ; seven_segment =
      Displays.of_alist
        (module Signal)
        ~count:num_seven_segment
        [ 0, Seven_segment.display_hex ~digits:1 count ]
  }
;;
