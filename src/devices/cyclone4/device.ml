open! Base

(* [open Quartzite] shadows this library's [Pll] and [Attribute] with core's. *)
module Cyclone4_pll = Pll
module Cyclone4_attribute = Attribute
open Quartzite

(* The Cyclone IV E family. A functor over [Part.t] because the M9K count differs between
   parts. [Pll] and [Attribute] are the same for every part.

   Cyclone IV E has no on-die ADC and no user flash. It loads its configuration into SRAM
   at power-up from a serial flash device on the board, so the argument also names that
   device. *)
module Make (P : sig
    val part : Part.t
    val pin_banks : (string * string) list option

    (* The serial configuration device, e.g., "EPCS64". The board designer chooses it, so
       it is an argument and not part data. *)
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
    ; (* One register per logic element. The fitter doesn't print total for registers to
         check this against. *)
      registers = P.part.logic_elements
    ; memory_bits = Block_ram.bits block_ram * block_ram_blocks
    ; multipliers = P.part.multiplier_elements
    ; (* The bank map lists the pins that can carry a signal, the total a fit report counts
         pin usage out of. With no map, no pin capacity is declared. *)
      pins = Option.value_map P.pin_banks ~default:0 ~f:List.length
    ; plls = P.part.plls
    }
  ;;

  (* The whole image (memory contents included), loads into SRAM from the serial device, so
     no configuration mode is needed. *)
  let memory_initialisation_assignments = []

  module Pll = Cyclone4_pll
  module Attribute = Cyclone4_attribute

  let configuration_device = P.configuration_device
  let configuration_image = `Jic P.configuration_device
  let on_die_adc = None
  let user_flash = None
end
