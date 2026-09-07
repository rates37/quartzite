(* device.ml *)
open! Base
open Quartzite

(* The MAX 10 family.

   This is a functor over [Part.t] because flash geometry and the number of ADC blocks
   differ between parts. [Pll] and [Attribute] don't, so they're shared. *)

module Make (P : sig
    val part : Part.t
  end) =
struct
  let family = Family.Max_10
  let part = P.part.name
  let block_ram = Block_ram.M9k

  module Pll = Pll
  module Attribute = Attribute

  (* MAX 10 is single-chip: the configuration flash is on the same die, so there is no
     external serial device. *)
  let configuration_image = `Pof

  module Adc = Adc.Make (P)
  module Ufm = Ufm.Make (P)

  (* These are [Some] even though neither [create] is written yet, because MAX 10 really
     does have both. [None] would mean "this device hasn't got one", and a design
     branching on that would quietly take the wrong path. *)
  let on_die_adc = Some (module Adc : Adc_intf.S)
  let user_flash = Some (module Ufm : Ufm_intf.S)
end
