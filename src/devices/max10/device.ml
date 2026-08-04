(* device.ml *)
open! Base
open Quartzite

(* The MAX 10 family.

   This is a functor over [Part.t] rather than one module because flash geometry and the
   number of ADC blocks differ between parts. [Pll] and [Attribute] don't, so they're
   shared. *)

module Make (P : sig
    val part : Part.t
  end) =
struct
  let family = Family.Max_10
  let part = P.part.name
  let block_ram = Block_ram.M9k

  module Pll = Pll
  module Attribute = Attribute
  module Adc = Adc.Make (P)
  module Ufm = Ufm.Make (P)

  (* These are [Some] even though neither [create] is written yet, because MAX 10 really
     does have both. [None] would mean "this device hasn't got one", and a design
     branching on that would quietly take the wrong path. An unimplemented [create] at
     least fails loudly. *)
  let on_die_adc = Some (module Adc : Adc_intf.S)
  let user_flash = Some (module Ufm : Ufm_intf.S)
end
