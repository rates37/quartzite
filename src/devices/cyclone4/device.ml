(* device.ml *)
open! Base

(* Core has a [Pll] and an [Attribute] of its own, holding the implementations these two
   are built from, and [open Quartzite] shadows this library's. Bind them first. *)
module Cyclone4_pll = Pll
module Cyclone4_attribute = Attribute
open Quartzite

(* The Cyclone IV E family.

   A functor over [Part.t] for the same reason as the MAX 10 device: the M9K count differs
   between parts. [Pll] and [Attribute] don't, so they're shared.

   Cyclone IV E has no on-die ADC and no user flash. Its configuration is held in SRAM and
   loaded at power-up from a serial flash device on the board, which is why the argument
   also names that device. *)

module Make (P : sig
    val part : Part.t
    val pin_banks : (string * string) list option

    (** The serial configuration device the FPGA loads from, e.g. "EPCS64". Chosen by
        whoever designed the board, so it is an argument rather than part data. *)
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

  (* The whole image, memory contents included, is loaded into SRAM from the serial
     device, so no configuration mode has to ask for them. *)
  let memory_initialisation_assignments = []

  module Pll = Cyclone4_pll
  module Attribute = Cyclone4_attribute

  let configuration_device = P.configuration_device
  let configuration_image = `Jic P.configuration_device
  let on_die_adc = None
  let user_flash = None
end
