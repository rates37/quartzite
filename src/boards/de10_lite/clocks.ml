(* clocks.ml *)
open! Base
open Quartzite

(* The three oscillators wired to the FPGA.

   [Oscillator] holds the [Clock.t] values themselves. *)

module Oscillator = struct
  (* Port names are Intel's, lowercased. The DE10-Lite user manual calls these
     MAX10_CLK1_50, MAX10_CLK2_50 and ADC_CLK_10. *)
  let clk1 = { Clock.name = "clk50"; port = "clock_50"; frequency_hz = 50_000_000 }
  let clk2 = { Clock.name = "clk50_2"; port = "clock2_50"; frequency_hz = 50_000_000 }
  let adc = { Clock.name = "adc_clk"; port = "clock_adc_10"; frequency_hz = 10_000_000 }
  let all = [ clk1; clk2; adc ]
end

type 'a t =
  { clk2 : 'a
  ; adc : 'a
  }
[@@deriving sexp_of, hardcaml]

let clocks = { clk2 = Oscillator.clk2; adc = Oscillator.adc }
