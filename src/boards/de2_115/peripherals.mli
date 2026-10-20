open! Base
open Hardcaml
open Quartzite

(** The DE2-115's peripherals beyond the switches, keys, red LEDs and displays.

    A design drives them through [peripherals]:

    {[
      empty_output
      |> O.update_peripherals ~f:(fun p ->
        { p with green_leds = { leds = i.switches.:[8, 0] } })
    ]}

    Both records are transparent. Sealing either with [Interface.S] alone would hide its
    fields from a design. *)

(** The nine green LEDs, LEDG0 to LEDG8 on the board and port [ledg] in the Verilog. Active
    high. *)
module Green_leds : sig
  val num_leds : int

  module I = Interface.Empty

  module O : sig
    type 'a t = { leds : 'a } [@@deriving sexp_of]

    include Interface.S with type 'a t := 'a t
  end

  (** The green LEDs' pins. *)
  val pin_groups : (string * Pin.t list) list

  (** A false path to the green LEDs. *)
  val sdc_constraints : Sdc.t list

  (** Empty. *)
  val tristate_ports : Tristate_wrapper.Port.t list
end

(** The 36 I/O pins of the GPIO header ([gpio\[0\]] to [gpio\[35\]]). 3.3 V with JP6 in its
    default position and not 5 V tolerant. See [Quartzite_drivers.Gpio]. *)
module Gpio : module type of Quartzite_drivers.Gpio.Make (struct
    let pins = Pins.gpio
  end)

(** The VGA connector: 8 bits per colour through an ADV7123 DAC. See
    [Quartzite_drivers.Vga]. *)
module Vga : module type of Quartzite_drivers.Vga.Make (struct
    let red_bits = 8
    let green_bits = 8
    let blue_bits = 8

    module Dac = Quartzite_drivers.Vga.Adv7123

    let pins = Pins.vga
  end)

(** 2 MB SRAM. See [Quartzite_drivers.Sram]. *)
module Sram : module type of Quartzite_drivers.Sram.Make (struct
    let address_bits = 20
    let chip = Quartzite_drivers.Sram.Chip.is61wv102416bll_10
    let pins = Pins.sram
  end)

(** 128 MB SDRAM, two chips on one 32-bit bus. See [Quartzite_drivers.Sdram]. *)
module Sdram : module type of Quartzite_drivers.Sdram.Make (struct
    let data_bits = 32
    let row_bits = 13
    let column_bits = 10
    let bank_bits = 2
    let chips = 2
    let cas_latency = 3
    let chip = Quartzite_drivers.Sdram.Chip.is42s16320d_7
    let pins = Pins.sdram
  end)

module I : sig
  type 'a t =
    { gpio : 'a Gpio.I.t
    ; sram : 'a Sram.I.t
    ; sdram : 'a Sdram.I.t
    }
  [@@deriving sexp_of]

  include Interface.S with type 'a t := 'a t
end

module O : sig
  type 'a t =
    { green_leds : 'a Green_leds.O.t
    ; gpio : 'a Gpio.O.t
    ; vga : 'a Vga.O.t
    ; sram : 'a Sram.O.t
    ; sdram : 'a Sdram.O.t
    }
  [@@deriving sexp_of]

  include Interface.S with type 'a t := 'a t
end

val pin_groups : (string * Pin.t list) list
val sdc_constraints : Sdc.t list
val tristate_ports : Tristate_wrapper.Port.t list
