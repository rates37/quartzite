open! Base
open Hardcaml
open Quartzite

(* Not every board has green LEDs, so they are a [Peripheral.S]. The board passes one
   [Peripheral.S] to [Board_intf.S], so each peripheral is a field of the records below. *)
module Green_leds = struct
  let num_leds = List.length Pins.green_leds

  module I = Interface.Empty

  module O = struct
    type 'a t = { leds : 'a [@bits num_leds] [@rtlname "ledg"] }
    [@@deriving sexp_of, hardcaml]
  end

  let pin_groups = [ "green_leds", Pins.green_leds ]
  let sdc_constraints = [ Sdc.false_path_to_pins Pins.green_leds ]
  let tristate_ports = []
end

module _ : Peripheral.S = Green_leds

module Gpio = Quartzite_drivers.Gpio.Make (struct
    let pins = Pins.gpio
  end)

module Vga_config = struct
  let red_bits = 8
  let green_bits = 8
  let blue_bits = 8

  module Dac = Quartzite_drivers.Vga.Adv7123

  let pins = Pins.vga
end

module Vga = Quartzite_drivers.Vga.Make (Vga_config)

module Sram_config = struct
  let address_bits = 20
  let chip = Quartzite_drivers.Sram.Chip.is61wv102416bll_10
  let pins = Pins.sram
end

module Sram = Quartzite_drivers.Sram.Make (Sram_config)

module Sdram_config = struct
  let data_bits = 32
  let row_bits = 13
  let column_bits = 10
  let bank_bits = 2
  let chips = 2
  let cas_latency = 3
  let chip = Quartzite_drivers.Sdram.Chip.is42s16320d_7
  let pins = Pins.sdram
end

module Sdram = Quartzite_drivers.Sdram.Make (Sdram_config)

(* [Gpio], [Vga], [Sram] and [Sdram] name their own ports after their pins, so the fields don't
   need [@rtlprefix]. *)
module I = struct
  type 'a t =
    { gpio : 'a Gpio.I.t
    ; sram : 'a Sram.I.t
    ; sdram : 'a Sdram.I.t
    }
  [@@deriving sexp_of, hardcaml]
end

module O = struct
  type 'a t =
    { green_leds : 'a Green_leds.O.t
    ; gpio : 'a Gpio.O.t
    ; vga : 'a Vga.O.t
    ; sram : 'a Sram.O.t
    ; sdram : 'a Sdram.O.t
    }
  [@@deriving sexp_of, hardcaml]
end

let pin_groups =
  List.concat
    [ Green_leds.pin_groups
    ; Gpio.pin_groups
    ; Vga.pin_groups
    ; Sram.pin_groups
    ; Sdram.pin_groups
    ]
;;

let sdc_constraints =
  List.concat
    [ Green_leds.sdc_constraints
    ; Gpio.sdc_constraints
    ; Vga.sdc_constraints
    ; Sram.sdc_constraints
    ; Sdram.sdc_constraints
    ]
;;

let tristate_ports =
  List.concat
    [ Green_leds.tristate_ports
    ; Gpio.tristate_ports
    ; Vga.tristate_ports
    ; Sram.tristate_ports
    ; Sdram.tristate_ports
    ]
;;
