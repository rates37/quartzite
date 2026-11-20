# Architecture

## The four main areas of the library

The image below shows the four main components to consider in the quartzite library architecture:

<img src="../img/four-main-components.png" alt="The four layers. Each board depends on the drivers, its device and core. Drivers and devices depend on core. Core depends on Hardcaml only." width="1080">

Layers depend downward only. A board depends on drivers, its device and core. Drivers and devices depend on core only, and not on each other. Core depends on Hardcaml / other libraries.

If a change seems to need core to know about a driver or a board, the change is likely in the wrong place. Raise it in an issue or reasonably justify the design change very well.

## The four main parts:

Most dev boards have switches, keys, an LED bank and seven-segment displays. Core assumes these four components as common to every board, so it can build features on them without knowing which board it is running on, or accessing them through peripherals.

`Board_intf.S` is the signature that every board will implement. For the four parts, it asks each board for:

- the width of the switches, keys and LEDs, or `Interface.Empty` if the board doesn't have that part
- the number of seven-segment displays (can be 0), and whether their decimal points are wired
- whether the keys and displays are active-low
- the port name of each part

Aside from these, core doesn't assume anything about the board. Because the four are part of the signature, core can build these features once for every board:

- `User_application` gives every design the fields `switches`, `buttons`, `leds` and `seven_segment`
- `Board_sim` can press keys, set switches and draw the LEDs and displays as text
- `Board_intf.Runtime` and the board test suite can run the exact same checks on every board

The four are the only parts core knows about. Anything else a board has, such as VGA or SDRAM, goes in the board's `Peripherals`.

## No universal interface

A design gets its own board's interface, at that board's widths. There is no single `User_application.I` every board shares. E.g., a design written for 10 switches does not make sense to run on a board with 4 switches (without further attention/modification).

A design that should run on any board is a functor over `Board_intf.S` that takes every width from the board:

```ocaml
module Make (B : Board_intf.S) = struct
  module Board = Design.Make (B)
  open Board

  let create (i : Signal.t I.t) = { empty_output with leds = ... num_leds ... }
end
```

## Boards:

A board author writes a `Board_intf.Basic` and passes it through `Board.Make`, which does the following:

- derives the full pin lists from `Pins.core` and the peripherals' pin groups
- checks what the type system can't:
  - the clocks are non-empty and include `primary_clock`
  - the named clocks and related clock groups name real clocks once each
  - `device` starts with the device's part number
  - the counts and port names agree with the pin table
  - each I/O bank has one voltage
  - each tristate port matches the peripheral's interface and pins

The result is a `Board_intf.S`. Each check in `Board.Make`'s `let () = ...` is a named function exposed in `board.mli`, such as `Board.check_clocks`. A new invariant should be a new named check, not another clause in an existing check. A board's mistakes fail when the board is linked.

### Never seal a board or a peripheral

`module De10_lite : Board_intf.S = ...` hides the record fields of every `I` and `O`, which means it would be impossible to write a design against it. State conformance separately:

```ocaml
module _ : Board_intf.S = De10_lite
```

`test/test_de10_lite.ml` has identity assertions, such as `let _pll_identity (t : De10_lite.Device.Pll.t) : Quartzite_max10.Pll.t = t`, which fail to compile if something is sealed. Follow that pattern when/if adding a new board or device.

### The list of boards

The list of boards is in `bin/boards/quartzite_boards.ml` with one entry per board. The command line takes it, and so do the examples in `examples/common/`, whose dune rule writes `target.ml` from the entry `BOARD` names. A new board also adds its library to `bin/boards/dune`, and to `test/dune` for its tests.

## Peripherals

A board has a `module Peripherals : Peripheral.S` module, with an `I`, an `O`, its `pin_groups`, its `sdc_constraints` and its `tristate_ports`. If there are no peripherals, the module can be `Peripheral.None`.

There is one slot (not a field per peripheral). Named slots would make core decide which peripherals are supported and force every board without one to fill it with a dummy peripheral, and adding a peripheral would then need to modify core. With one slot, adding a peripheral to a board only touches that board's directory, which limits the likelihood of introducing regressions. Instead, a design writes `i.peripherals.vga`.

## Absence versus zero

In Hardcaml, `[@bits 0]` does not compile and there is no support for a zero-width signal. To support an absent signal, use `[@length 0]`, which does compile, and contributes no ports. Because of this:

- `num_seven_segment` can be 0
- A seven segment digit without a decimal point is `seven_segment_decimal_point = false`, which makes its port 7 bits instead of 8
- The switches, keys and LED bank are each a module on the board: `Board_intf.Port` (one port, with a name and a width) or `Interface.Empty` (no port). `num_switches` and the other counts derive from them and may be 0. Inside a functor over `Board_intf.S`, `i.switches` has the abstract type `Signal.t B.Switches.t`
- Anything else a board might lack goes through `Peripheral.S`

## Polarity

In generated hardware, `Rtl_generator` applies polarity, and nothing else does. Active-low keys are inverted on the way in. Displays are packed, with `dp` as the top bit when the board wires it, and inverted if active-low on the way out. A design and a test always only positive/active high logic. `Board_sim` models the physical pins, so it applies the same flags from the other side. Polarity handling should not occur anywhere else.

## Reset

The primary clock's reset is `Reset.power_on`, a saturating 8-bit counter that holds reset for `Reset.power_on_cycles = 256` cycles. That is valid because Intel FPGAs can initialise registers at configuration. It is not valid for a PLL-derived domain, whose registers don't have a clock until the PLL locks. `Reset.synchronize` holds these domains in reset until the PLL is `locked`.

## The top level and the pin wrapper

Two Verilog modules are produced:

- `<board>_top`: from `Rtl_generator`: a port for every board pin, polarity applied, the power-on reset, the design inside. This is what `Board_sim` simulates.
- `<board>_top_pads`: from `Tristate_wrapper`: the module that Quartus compiles. It has a port only for the pins the design uses, and joins each bidirectional pin's input, output, and output-enable ports into one `inout` port, since a Hardcaml circuit doesn't directly support `inout`.

`Port_usage` decides which pins those are. It walks the elaborated circuit bit by bit through selects, concatenation, bitwise operations and mux cases, and finds the input bits that reach an output. Through any other operation, every bit of the operand counts. An input bit no output depends on is left off, and its `.qsf` assignment and any `.sdc` line that only names that unused input are also omitted.A bidirectional pin whose output enable is a constant 0 and does not get read is also left off. Other outputs keep their pins even when constant.

The wrapper can also instantiate a module beside the core, such as Intel's SDRAM controller, as it has `inout` ports that a Hardcaml design alone won't support. `Wrapper_instance` describes that module, and `Core_port` describes the ports a design adds to the top level to reach it.

## What a design contributes

`Constraints.Make (B)` derives the `.qsf` and `.sdc` from the board. Anything else is design data: a PLL needs `derive_pll_clocks`, a ROM a `.mif`, generated IP a `QIP_FILE`, a synchronous peripheral its `set_output_delay`. They reach the project through `Build_inputs`.

`Project.emit` builds a Quartus project in these steps:

1. It calls `Rtl_generator.circuit`, which elaborates the design inside `Build_inputs.collect`
2. During elaboration, the design and any driver it uses call `Build_inputs.contribute` with what they need, e.g., a `.mif` file or a `set_output_delay` line
3. `collect` gathers every contribution into one `Build_inputs.t`, which `Rtl_generator.circuit` returns beside the circuit
4. `Constraints` merges that `Build_inputs.t` with the board's own settings to write the `.qsf` and `.sdc` for the Quartus project
5. `Project.emit` writes those, the top-level Verilog and every file the design contributed into the Quartus project directory

Because a driver contributes while it elaborates, drivers stay ordinary functions of signals and a user writing a design doesn't need to add these manually. Outside a collect (e.g., in a simulation), a contribution is ignored.

`Build_inputs.t` combines like a set: two instances of the same IP contributing the same `.qip` give one line in the `.qsf`. Two contributors claiming `TOP_LEVEL_ENTITY`, or writing different files under one name, is an error.

## Drivers

A driver is a functor over what differs between boards. Each board applies it:

```ocaml
(* src/boards/de10_lite/peripherals.ml *)
module Vga = Quartzite_drivers.Vga.Make (struct
    let red_bits = 4
    let green_bits = 4
    let blue_bits = 4
    ...
  end)
```

There are two rules for every driver:

1. It has a simulation model, which a test attaches through `Board_sim.attach`. Without one, a design that uses the part cannot be tested in simulation
2. It doesn't rely on any board specific details

A driver checks its arguments when applied. It checks its pin table through the private `Pin_check`, and the widths of an interface a design passes it are checked through `Width_check`. See [Writing a driver](writing-a-driver.md) for details.

## Devices

A device library holds what differs between FPGA families and parts, e.g., the PLL, the block RAM type, the ADC, user flash, synthesis attributes and the I/O bank of each pin. Core defines the interfaces for these (`Device_intf`, `Pll_intf`, `Adc_intf`, `Ufm_intf`, `Attribute_intf`). The device library implements them. A part is an application of `Device.Make`. A feature a family or part does not have should be an `option` in `Device_intf`, e.g., `on_die_adc`, `user_flash` and `pin_banks`.

## `Design.Make`

`Design.Make (Board)` is what a user opens. It applies each core functor to the board and re-exports the result in one place: the design interface (`I`, `O`, `empty_output`), RTL generation, constraints and the Quartus project, simulation and hardware testing, memory for the board's device, and the `main` entry points. `src/core/design.ml` contains the full list. `design.ml` doesn't have an `.mli`, because a signature would seal the peripheral records that it re-exports.
