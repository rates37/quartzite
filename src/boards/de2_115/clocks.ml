(* clocks.ml *)
open! Base
open Quartzite

(* The three clock inputs wired to the FPGA.

   [Oscillator] holds the [Clock.t] values themselves. *)

module Oscillator = struct
  (* Port names are Intel's but lowercased. The DE2-115 user manual calls these CLOCK_50,
     CLOCK2_50 and CLOCK3_50. *)
  let clk1 = { Clock.name = "clk50"; port = "clock_50"; frequency_hz = 50_000_000 }
  let clk2 = { Clock.name = "clk50_2"; port = "clock2_50"; frequency_hz = 50_000_000 }
  let clk3 = { Clock.name = "clk50_3"; port = "clock3_50"; frequency_hz = 50_000_000 }
  let all = [ clk1; clk2; clk3 ]
end

type 'a t =
  { clk2 : 'a
  ; clk3 : 'a
  }
[@@deriving sexp_of, hardcaml]

let clocks = { clk2 = Oscillator.clk2; clk3 = Oscillator.clk3 }
