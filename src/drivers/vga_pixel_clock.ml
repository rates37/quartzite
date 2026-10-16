open! Base
open Quartzite
module Timing = Vga_timing

type t =
  { domain : Domain.t
  ; timing : Timing.t
  ; sdc_names : (string * string) option
  }

let create (module Pll : Pll_intf.S) ?(instance = "vga_pll") scope timing ~reference =
  let config =
    match Timing.pll_config (module Pll) ~input:reference.Domain.spec timing with
    | Ok config -> config
    | Error error ->
      raise_s
        [%message
          "The PLL cannot make this video mode's pixel clock"
            ~pixel_clock_hz:(timing.pixel_clock_hz : float)
            ~reference:(reference.spec : Clock.t)
            (error : Error.t)]
  in
  let pll =
    Pll.create ~instance scope config ~clock:reference.clock ~areset:reference.clear
  in
  (* derive_pll_clocks names a clock after the PLL output pin whose path starts with
     the instances above this one. The leading [*] matches them. *)
  let output = Printf.sprintf "*%s|auto_generated|pll1|clk[0]" instance in
  Build_inputs.contribute
    (Build_inputs.sdc
       [ Sdc.Asynchronous_clock_groups [ [ reference.spec.name ]; [ output ] ] ]);
  { domain = List.hd_exn pll.domains; timing; sdc_names = Some (output, output) }
;;

let of_domain domain timing = { domain; timing; sdc_names = None }
let domain t = t.domain
let timing t = t.timing
let sdc_clock t = Option.map t.sdc_names ~f:fst
let sdc_pll_output t = Option.map t.sdc_names ~f:snd
