# Peripherals

This page is for applying drivers that already exist. For a part that doesn't have a driver yet, you need to write the driver first: see [Writing a driver](../writing-a-driver.md).

## Peripherals

Anything beyond the four fixed parts (switches, keys, the LED bank, the displays) reaches a design through the board's single `Peripherals : Peripheral.S`. Core never directly needs to name a peripheral. A board with no other peripherals just writes:

```ocaml
(* peripherals.ml *)
include Peripheral.None
```

### One peripheral

A peripheral is an `I`, an `O`, along with its pin groups and its timing constraints. For example, the DE2-115's green LEDs:

```ocaml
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
```

`tristate_ports` is empty because every green LED pin is an output pin. The [Pins that read and drive](#pins-that-read-and-drive) section covers pins that can both read and drive.

A few common sense guidelines:

- Name fields logically, and ports physically: The design writes `leds`, the Verilog port is `ledg` through `[@rtlname]`, matching the pin table of the DE2-115
- The widths come from the pin table (`List.length Pins.green_leds`), not a literal
- Do not seal it with `module Green_leds : Peripheral.S = ...`, which hides `leds`. The `module _ : Peripheral.S = Green_leds` line states conformance without hiding its fields
- Nested interfaces typically need a prefix, otherwise their fields may flatten to bare names that will collide between peripherals: `{ lcd : 'a Lcd.O.t [@rtlprefix "lcd_"] }`

### The board's bundle

The board's `Peripherals` is a record containing every peripheral as a separate field. The DE2-115's (at time of writing) holds the green LEDs, the GPIO header and VGA:

```ocaml
module Gpio = Quartzite_drivers.Gpio.Make (struct
    let pins = Pins.gpio
  end)

module Vga = Quartzite_drivers.Vga.Make (struct
    let red_bits = 8
    let green_bits = 8
    let blue_bits = 8

    module Dac = Quartzite_drivers.Vga.Adv7123

    let pins = Pins.vga
  end)

module I = struct
  type 'a t = { gpio : 'a Gpio.I.t } [@@deriving sexp_of, hardcaml]
end

module O = struct
  type 'a t =
    { green_leds : 'a Green_leds.O.t
    ; gpio : 'a Gpio.O.t
    ; vga : 'a Vga.O.t
    }
  [@@deriving sexp_of, hardcaml]
end

let pin_groups = Green_leds.pin_groups @ Gpio.pin_groups @ Vga.pin_groups
(* and the same for [sdc_constraints] and [tristate_ports] *)
```

`Vga.Make` checks, at elaboration, that `pins` has one pin per bit of each port, and raises an error if the number of pins does not match the port width or if the naming of the port differs.

A board using a driver from `src/drivers` must add `quartzite_drivers` to its dune `libraries`.

Keep both records flat: one field per part, each with its own `[@rtlprefix]`. This way (with a flat record), `O.update_peripherals` reaches any part in one update. Nothing enforces this, but it's a useful convention for clarity.

A design drives the parts it uses through `O.update_peripherals`:

```ocaml
empty_output
|> O.update_peripherals ~f:(fun p -> { p with green_leds = { leds = i.switches.:[8, 0] } })
```

`Board.Make` builds `Pins.all` and `Pins.groups` from `Pins.core` plus `pin_groups`, so the peripheral's pins reach the `.qsf` under their own heading, and its constraints reach the `.sdc`, with nothing else to change.

The `.mli`:

```ocaml
module Green_leds : sig
  val num_leds : int

  module I = Interface.Empty

  module O : sig
    type 'a t = { leds : 'a } [@@deriving sexp_of]

    include Interface.S with type 'a t := 'a t
  end

  val pin_groups : (string * Pin.t list) list
  val sdc_constraints : Sdc.t list
  val tristate_ports : Tristate_wrapper.Port.t list
end

module Gpio : module type of Quartzite_drivers.Gpio.Make (struct
    let pins = Pins.gpio
  end)

module I : sig
  type 'a t = { gpio : 'a Gpio.I.t } [@@deriving sexp_of]

  include Interface.S with type 'a t := 'a t
end

module O : sig
  type 'a t =
    { green_leds : 'a Green_leds.O.t
    ; gpio : 'a Gpio.O.t
    }
  [@@deriving sexp_of]

  include Interface.S with type 'a t := 'a t
end

val pin_groups : (string * Pin.t list) list
val sdc_constraints : Sdc.t list
val tristate_ports : Tristate_wrapper.Port.t list
```

`Board_intf.S` hides any module in `Peripherals` beyond the signature, so a design reaches `Gpio` as `Quartzite_de2_115.Peripherals.Gpio`.

`Gpio`'s argument is just `Pins.gpio`. A driver with additional info/config, such as VGA or SDRAM, gets its argument as a named module, so each number is written just once. The `.ml` defines it and applies the driver to it:

```ocaml
module Sdram_config = struct
  let data_bits = 32
  let row_bits = 13
  (* ... *)
  let pins = Pins.sdram
end

module Sdram = Quartzite_drivers.Sdram.Make (Sdram_config)
```

and the `.mli` gives its signature, types only, and applies the driver to the same name:

```ocaml
module Sdram_config : sig
  val data_bits : int
  val row_bits : int
  (* ... *)
  val pins : Pin.t list
end

module Sdram : module type of Quartzite_drivers.Sdram.Make (Sdram_config)
```

A design can then read the relevant info, e.g., `Peripherals.Sdram_config.data_bits`.

### Pins that read and drive

Hardcaml doesn't natively support an `inout` port. A peripheral with bidirectional pins gives the top level an input, an output and an output-enable port for them, and lists the three in `tristate_ports` with the name of the pins' port as `pad`. `Rtl_generator` then writes `Tristate_wrapper`'s module, `<board>_top_pads.v`, which turns the three into one `inout` port and is the Quartus project's top level entity.

`Board.Make` checks: the three ports exist with the declared width, and the pin table has one pin per bit of `pad`.

`Gpio` does all of this for a header. A peripheral of another kind on bidirectional pins, such as an SDRAM data bus, uses `Tristate_wrapper.Port.t` in the same way.

### Absence and zero

If one board has green LEDs and another does not, the second board should not have a field for them, (as opposed to having a field with a count of 0). Furthermore, `[@bits 0]` does not compile anyway. `num_seven_segment = 0` is allowed, because the displays are a list and `[@length 0]` will not contributes any ports.

A board with no switches, no keys or no LED bank says `module Switches = Interface.Empty` (or `Keys`, `Leds`), and leaves those pins out of `Pins.core`. In doing this, the design gets no port for it and `num_switches` is 0. `Board_tests.Without_switches` is an example.

On such a board `i.switches` is not a signal and a design for it does not read the field. A design written as a functor over `Board_intf.S` gets `Signal.t B.Switches.t` on every board, an abstract type, and goes through `B.Switches.to_list` and `B.Leds.map`. A design for one concrete board keeps `i.switches` as a signal, because the board's `.mli` states `with type 'a t = 'a`. `Sim.set_switch` and `Sim.press` will raise on a board without the peripheral.

Generic, parameterised drivers (e.g., VGA, SDRAM) belong in `src/drivers`, with the board instantiating them in its `peripherals.ml`.
