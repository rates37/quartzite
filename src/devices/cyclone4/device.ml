open! Base
module Cyclone4_pll = Pll
module Cyclone4_attribute = Attribute
open Quartzite

module Make (P : sig
    val part : Part.t
    val pin_banks : (string * string) list option
    val configuration_device : string
  end) =
struct
  let family = Family.Cyclone_iv_e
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

  let memory_initialisation_assignments = []

  module Pll = Cyclone4_pll
  module Attribute = Cyclone4_attribute

  let configuration_device = P.configuration_device
  let configuration_image = `Jic P.configuration_device
  let on_die_adc = None
  let user_flash = None
end
