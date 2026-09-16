(* device.ml *)
open! Base
open Quartzite

(* The MAX 10 family.

   This is a functor over [Part.t] because flash geometry and the number of ADC blocks
   differ between parts. [Pll] and [Attribute] don't, so they're shared. *)

module Make (P : sig
    val part : Part.t

    (** Per package, thus it comes here alongside the part rather than from [Part.t]. *)
    val pin_banks : (string * string) list option
  end) =
struct
  let family = Family.Max_10
  let part = P.part.name
  let jtag_idcode = P.part.jtag_idcode
  let pin_banks = P.pin_banks
  let block_ram = Block_ram.M9k
  let block_ram_blocks = P.part.block_ram_blocks
  let memory_primitive = "altsyncram"

  (* Without this the fitter stops at error 16031, "Current Internal Configuration mode
     does not support memory initialization or ROM. Select Internal Configuration mode with
     ERAM." MAX 10 configures from flash on the same die, and only the modes with ERAM in
     the name put memory contents into the image that flash holds. The compressed mode is
     what Quartus defaults to without initialised memory, so this changes nothing else. *)
  let memory_initialisation_assignments =
    [ "INTERNAL_FLASH_UPDATE_MODE", "\"SINGLE COMP IMAGE WITH ERAM\"" ]
  ;;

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
