(* A DE10-Lite design inspected and controlled from the host with In-System Sources and
   Probes, with no register map.

   - [count] steps by [rate] about 50 times a second and shows on LEDR.
   - [rate] is a source the host writes. It starts at 1.
   - [cycles] counts clock cycles. Nothing reads it but its probe. *)

open! Base
open Hardcaml
open Signal
open Quartzite
module Board = Design.Make (Quartzite_de10_lite.De10_lite)
open Board

let rate_default = Bits.of_int ~width:8 1

let create scope (i : Signal.t I.t) =
  let domain = primary_domain i in
  let rate = Probe.source scope ~clock:i.clock ~name:"rate" ~default:rate_default in
  let tick = Utilities.With_domain.strobe_hz ~domain ~hz:50.0 in
  let count =
    reg_fb (Domain.reg_spec domain) ~enable:tick ~width:num_leds ~f:(fun c ->
      c +: uresize rate num_leds)
  in
  let cycles =
    Utilities.free_running_counter ~clock:i.clock ~clear:i.clear ~enable:vdd ~width:32
  in
  let (_ : Signal.t) = Probe.probe scope ~clock:i.clock ~name:"cycles" cycles in
  { empty_output with leds = Probe.probe scope ~clock:i.clock ~name:"count" count }
;;
