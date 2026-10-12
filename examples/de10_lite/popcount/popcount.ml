(* A DE10-Lite design whose logic is one Verilog module, popcount.v, beside this file.
   [External_rtl.Make] instantiates it, copies the file into the project directory and names
   it in the .qsf.

   - HEX0 shows how many switches are up, in hex, 0 to A
   - LEDR0 to LEDR9 show the same number as a bar

   Cyclesim cannot read Verilog, so a simulation runs [count_ones] instead. The board runs
   the Verilog and the test runs the Hardcaml, so the two must agree. This is a potential
   source of error/discrepancy between simulation and synthesis, so this should be used
   sparingly where possible. *)

open! Base
open Hardcaml
open Signal
open Quartzite
module Board = Design.Make (Quartzite_de10_lite.De10_lite)
open Board

let count_bits = 4

(* The module's ports, with its names and widths. Nothing checks them against the file. A
   wrong name or width shows up as an analyser error a few minutes into a compile.

   NOTE: make sure you check these against the Verilog before a compile. *)
module Ports = struct
  module I = struct
    type 'a t = { data : 'a [@bits num_switches] } [@@deriving hardcaml]
  end

  module O = struct
    type 'a t = { count : 'a [@bits count_bits] } [@@deriving hardcaml]
  end
end

(* Relative to the repository root. [Project.emit] resolves it when the program runs and
   copies the file beside the .qsf. *)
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
