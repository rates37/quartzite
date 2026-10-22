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

(** The arguments [Vga] is applied to, so a design can read them, e.g.,
    [Vga_config.red_bits]. *)
module Vga_config : sig
  val red_bits : int
  val green_bits : int
  val blue_bits : int

  module Dac = Quartzite_drivers.Vga.Adv7123

  val pins : Pin.t list
end

(** The VGA connector: 8 bits per colour through an ADV7123 DAC. See
    [Quartzite_drivers.Vga]. *)
module Vga : module type of Quartzite_drivers.Vga.Make (Vga_config)

(** The arguments [Sram] is applied to, so a design can read them, e.g.,
    [Sram_config.address_bits]. *)
module Sram_config : sig
  val address_bits : int
  val chip : Quartzite_drivers.Sram.Chip.t
  val pins : Pin.t list
end

(** 2 MB SRAM. See [Quartzite_drivers.Sram]. *)
module Sram : module type of Quartzite_drivers.Sram.Make (Sram_config)

(** The arguments [Sdram] is applied to, so a design can read them, e.g.,
    [Sdram_config.data_bits]. *)
module Sdram_config : sig
  val data_bits : int
  val row_bits : int
  val column_bits : int
  val bank_bits : int
  val chips : int
  val cas_latency : int
  val chip : Quartzite_drivers.Sdram.Chip.t
  val pins : Pin.t list
end

(** 128 MB SDRAM, two chips on one 32-bit bus. See [Quartzite_drivers.Sdram]. *)
module Sdram : module type of Quartzite_drivers.Sdram.Make (Sdram_config)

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
