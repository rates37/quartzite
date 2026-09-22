open! Base

module type S = sig
  val family : Family.t
  val part : string
  val jtag_idcode : int
  val block_ram : Block_ram.t
  val block_ram_blocks : int
  val capacity : Capacity.t
  val memory_primitive : string
  val memory_initialisation_assignments : (string * string) list

  module Pll : Pll_intf.S
  module Attribute : Attribute_intf.S

  val configuration_image : [ `Pof | `Jic of string ]
  val pin_banks : (string * string) list option
  val on_die_adc : (module Adc_intf.S) option
  val user_flash : (module Ufm_intf.S) option
end
