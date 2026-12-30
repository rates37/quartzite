open! Base

(* [open Quartzite] shadows this library's [Pll] and [Attribute] with core's. *)
module Max10_pll = Pll
module Max10_attribute = Attribute
open Quartzite

(* The MAX 10 family. A functor over [Part.t] because flash geometry and the ADC block
   count differ between parts. [Pll] and [Attribute] are the same for every part. *)
module Make (P : sig
    val part : Part.t

    (* Per package, so it comes with the part and not from [Part.t]. *)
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
    ; (* One register per logic element. *)
      registers = P.part.logic_elements
    ; memory_bits = Block_ram.bits block_ram * block_ram_blocks
    ; multipliers = P.part.multiplier_elements
    ; pins = Option.value_map P.pin_banks ~default:0 ~f:List.length
    ; plls = P.part.plls
    }
  ;;

  (* Without this the fitter stops at Error (16031): "Current Internal Configuration mode
     does not support memory initialization or ROM. Select Internal Configuration mode with
     ERAM." MAX 10 configures from flash on its own die, and only the modes with ERAM in the
     name put memory contents into that image. *)
  let memory_initialisation_assignments =
    [ "INTERNAL_FLASH_UPDATE_MODE", "\"SINGLE IMAGE WITH ERAM\"" ]
  ;;

  module Pll = Max10_pll
  module Attribute = Max10_attribute

  (* The configuration flash is on the FPGA die, so there is no external device. *)
  let configuration_image = `Pof

  module Adc = Adc.Make (P)

  module Ufm = Ufm.Make (struct
      let part = P.part
      let memory_initialisation_assignments = memory_initialisation_assignments
    end)

  let on_die_adc = Some (module Adc : Adc_intf.S)
  let user_flash = Some (module Ufm : Ufm_intf.S)
end
