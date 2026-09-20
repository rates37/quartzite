(* popcount.ml *)

(* A DE10-Lite design whose only logic is a Verilog module nobody wrote in Hardcaml.
   `popcount.v` sits beside this file, counts the bits set in a word, and is instantiated
   through [External_rtl.Make], which also copies the file into the project directory and
   names it in the .qsf.

   - HEX0 shows how many switches are up, in hex, 0 to A
   - LEDR0 to LEDR9 show the same number as a bar

   The Verilog is combinational and takes the switches straight from the pins, so the
   displays follow the switches with no clock involved.

   Cyclesim cannot read Verilog, so [count_ones] below is what a simulation runs instead.
   The two are meant to agree: the design compiled onto the board runs the Verilog, and
   the test beside this runs the Hardcaml. *)

open! Base
open Hardcaml
open Signal
open Quartzite
module Board = Design.Make (Quartzite_de10_lite.De10_lite)
open Board

let count_bits = 4

(* The module's ports, in its spellings and at its widths. Nothing checks these against
   the file: a port named or sized wrongly here is an analyser error naming the port, out
   of a compile that takes a few minutes to reach it. TODO: perhaps look into a better
   approach? *)
module Ports = struct
  module I = struct
    type 'a t = { data : 'a [@bits num_switches] } [@@deriving hardcaml]
  end

  module O = struct
    type 'a t = { count : 'a [@bits count_bits] } [@@deriving hardcaml]
  end
end

(* Relative to the repository root. [Project.emit] resolves it when the
   program runs and copies the file into the project directory, so what Quartus`
   compiles is next to the .qsf. *)
let verilog_source = "examples/de10_lite/popcount/popcount.v"

module Verilog_popcount = External_rtl.Make (struct
    let entity = "popcount"
    let sources = [ External_rtl.Source.file verilog_source ]

    module I = Ports.I
    module O = Ports.O
  end)

(* What a simulation runs in place of the Verilog. *)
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
