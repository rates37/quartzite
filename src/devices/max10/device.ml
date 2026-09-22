open! Base
module Max10_pll = Pll
module Max10_attribute = Attribute
open Quartzite

module Make (P : sig
    val part : Part.t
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

  let capacity =
    { Capacity.logic_elements = P.part.logic_elements
    ; registers = P.part.logic_elements
    ; memory_bits = Block_ram.bits block_ram * block_ram_blocks
    ; multipliers = P.part.multiplier_elements
    ; pins = Option.value_map P.pin_banks ~default:0 ~f:List.length
    ; plls = P.part.plls
    }
  ;;

  let memory_initialisation_assignments =
    [ "INTERNAL_FLASH_UPDATE_MODE", "\"SINGLE IMAGE WITH ERAM\"" ]
  ;;

  module Pll = Max10_pll
  module Attribute = Max10_attribute

  let configuration_image = `Pof

  module Adc = Adc.Make (P)
  module Ufm = Ufm.Make (P)

  let on_die_adc = Some (module Adc : Adc_intf.S)
  let user_flash = Some (module Ufm : Ufm_intf.S)
end
