# Concepts

This document covers a few core ideas to quartzite that the rest of the docs will assume.

## The board is a module:

Each supported board is an OCaml module, such as `Quartzite_de10_lite.De10_lite`. Functor application turns it into everything a design needs, as shown below:

```ocaml
open Hardcaml
open Signal
open Quartzite

module Board = Design.Make (Quartzite_de10_lite.De10_lite)
open Board

let create (i : Signal.t I.t) = { empty_output with leds = uresize i.switches num_leds }

let () = main_simple create
```

After `open Board`, these are in scope:

| Name                                             | What it is                                                          |
| ------------------------------------------------ | ------------------------------------------------------------------- |
| `I`, `O`                                         | the design's inputs and outputs, sized appropriately for this board |
| `empty_output`                                   | every output driven to zero/idle                                    |
| `num_leds`, `num_switches`, `primary_clock`, ... | the board's own values                                              |
| `Sim`                                            | a simulator of the whole board                                      |
| `main_simple`, `main`                            | the executable: Verilog, the Quartus project, compile, program      |
| `Memory`, `Build_inputs`, `External_rtl`, ...    | library primitives/functions, set up for this board's FPGA          |

A 'design' is a function from `I` to `O`. Changing the target board means changing the module in the `Design.Make` line. By using `num_leds` and not `10`, nothing else has to change. A design that hard-codes ten switches fails to compile with a board that only has eight, instead of producing a wrong bitstream or failing later in the Quartus fitter.

`main_simple` takes a `create` with no `Scope.t`. `main` takes one with a scope, `create scope i`. `Sim.create_simple` and `Sim.create` split the same way.

A design needs the scope when it calls something that takes one:

- A part that instantiates a vendor primitive or a module: `Pll.create`, `Memory`, `External_rtl`, `Jtag_master`, `Jtag_uart`, `Probe`, `Sdram`, and the VGA pixel clock and text mode. Each takes the scope as its first argument. The board simulator builds the design in a flattened scope, and `Pll.create`, `Memory`, `Probe` and `Sdram` then build a model Cyclesim can run in place of the vendor primitive. In the generated Verilog they instantiate the primitive, so the same design code serves both. `External_rtl` builds a model only when given `~simulation_model`, and raises in simulation without one.
- `User_application.hierarchical`, which keeps a part as its own module in the generated Verilog, so it appears separately in Quartus' area report and in a waveform viewer.

A design that calls none of these can use `main_simple` and `Sim.create_simple`.

## Active-high / Positive logic:

A design never sees how the board is wired. On the DE10-Lite the keys are active low/NC, and the displays light a segment when its pin is low. Other boards can and do vary. A design doesn't need to consider either of those. For example:

- `i.buttons` reads 1 while "a key is pressed"
- A 1 in a display's segment bit lights that segment
- An LED bit of 1 turns that LED on

On the DE10-Lite, the values at the pin and in the design are:

| Event                 | At the pin               | In the top level | In the design                         |
| --------------------- | ------------------------ | ---------------- | ------------------------------------- |
| KEY0 pressed          | `key[0]` reads 0         | inverted         | `i.buttons.:(0)` reads 1 when pressed |
| segment a of HEX0 lit | `hex0[0]` is driven to 0 | inverted         | bit 0 of display 0's `segments` is 1  |
| LEDR0 lit             | `ledr[0]` is driven 1    | passed through   | bit 0 of `leds` is 1                  |

The board module records each part's polarity, and the generated top level inverts where needed. This removes the responsibility of the user to use `~:` appropriately, and means that the same design works without changes on two boards that could have different active high/low logic levels.

The mapping from ports to pin locations can be seen by running `quartzite pins -board <id>`. For example:

```
$ quartzite pins -board de10_lite
DE10-Lite pins (10M50DAF484C7G, 185 assigned)

core
  port             location  I/O standard           bank
  clock_50         PIN_P11   3.3-V LVTTL            3
  clock2_50        PIN_N14   3.3-V LVTTL            6
  clock_adc_10     PIN_N5    3.3-V LVTTL            2
  sw[0]            PIN_C10   3.3-V LVTTL            7
  sw[1]            PIN_C11   3.3-V LVTTL            7
  sw[2]            PIN_D12   3.3-V LVTTL            7
...
```

Note all ports here are lower-case, as Hardcaml emits. This diverges slightly from some common pin assignments/tables, however since the user should rarely need to inspect the generated Verilog and the pin assignments are handled by quartzite, it's not a big issue.

## `I` and `O`:

```ocaml
(* I *)
{ clock
; clear
; other_clocks
; switches
; buttons
; peripherals
}

(* O *)
{ leds
; seven_segment
; peripherals
}
```

Four parts are assumed to be on every board: `switches`, `buttons`, `leds` and `seven_segment`. Their widths come from the board. Everything else the board has, such as VGA, SDRAM or a GPIO header, is a field of `peripherals`, which has different fields on each board. Each [board's page](../boards/README.md) lists them.

`empty_output` drives every output to zero/off. A design overrides only the outputs it drives. The `O.update_peripherals` function reaches one/many peripheral(s) without needing to specify every field:

```ocaml
{ empty_output with leds = i.switches }
|> O.update_peripherals ~f:(fun p -> { p with vga = vga_out; gpio = gpio_out })
```

`Seven_segment` and `Displays` turn a number into glyphs on the displays. See [Seven-segment displays](../guides/displays.md).

## Clocks and reset

`i.clock` is the board's primary oscillator (`quartzite boards` lists each board's clocks). `i.clear` is its reset: high for a fixed number of cycles after the FPGA is configured, then low. quartzite generates that power-on reset, so a design does not need a reset button.

`primary_domain i` bundles the clock, its reset and its frequency into one `Domain.t`, which the helpers in `Utilities` and some of the drivers take.

`i.other_clocks` contains the board's other oscillators. They have no domain reset of their own. A clock from a PLL needs a different reset, held until the PLL has locked. [Clocks and PLLs](../guides/clocks-and-plls.md) explains in detail.

## From design to board

A design goes through the steps below. The steps in "OCaml only" don't need a Quartus install, so a design can be written, simulated and turned into Verilog + a Quartus project on any machine.

```mermaid
flowchart LR
  subgraph ocaml["OCaml only"]
    design["design.ml<br/>create : I -> O"] --> make["Design.Make (Board)"]
    make --> sim["Sim<br/>dune runtest"]
    make --> emit["main.exe -emit-project<br/>Verilog, .qsf, .sdc, .qpf"]
  end
  subgraph quartus["needs Quartus"]
    emit --> compile["Quartus compile<br/>output_files/*.sof"]
    subgraph board["needs a board"]
      fpga["the FPGA, until power-off"]
      flash["configuration flash"]
    end
    compile -->|"quartzite program<br/>(the .sof over JTAG)"| fpga
    compile -->|"quartzite flash<br/>(a .pof on a MAX 10, a .jic on a Cyclone IV)"| flash
  end
```

`quartzite flash` converts the `.sof` into the image the board's flash takes before writing it.

## What quartzite generates

The diagram below shows what quartzite generates from source code to Verilog/Quartus files. Each arrow points from a module to the module/component it is inside: the design's circuit is instantiated in `<board>_top.v`, which is instantiated in `<board>_top_pads.v`, which is then used in the quartus project (described by the quartus project files at the bottom).

<p>
<img src="../img/quartzite-docs-diagrams.png" alt="quartzite generation output" height="520" align="center" />
</p>

All of this comes from the board module and the design. The `.qsf` comes from the board's pin table, filtered to the pins the design uses. Nothing is written by hand (or by Quartus).

`<board>_top_pads.v` is the top-level module that Quartus compiles. It leaves out the input pins that the design never reads, so an unused pin is not emitted as a warning during Quartus compilation. It also turns the board's bidirectional pins, such as a GPIO header, into the separate input, output and enable signals that a Hardcaml design uses. [The Quartus project](../reference/quartus-project.md#pins-a-design-does-not-use) for more details.

## Contributions

A driver can add to the Quartus project while it is being built into a design. For example, a PLL adds `derive_pll_clocks` to the `.sdc`, the VGA driver adds output delays for its pins, a memory with initial contents adds a `.mif` file, etc. These are all contributed separately by `Build_inputs.contribute`, so the design does not have to manually pass a record of contributions around and peripherals/components don't need to be aware of one another. The driver adds what it needs, and quartzite collects it when it builds the project.

```mermaid
flowchart LR
  subgraph collect["Build_inputs.collect, around the design's create"]
    pll["Pll.create"]
    vga["Vga_pixel_clock and Vga"]
    rom["Memory.rom"]
  end
  pll -->|derive_pll_clocks| sdc[".sdc"]
  vga -->|"set_clock_groups<br/>set_output_delay"| sdc
  rom -->|MIF_FILE| qsf[".qsf"]
  rom -->|"the ROM's .mif"| dir["the project directory"]
```

Each part calls `Build_inputs.contribute` as it is built. `Rtl_generator` wraps the design's `create` in `Build_inputs.collect`, and the `.sdc`, the `.qsf` and the project directory are written using what it collected.

So the `.sdc` of a design with VGA contains automatically generated lines such as the following:

```
create_clock -name clk50 -period 20.000 [get_ports clock_50]
derive_pll_clocks
derive_clock_uncertainty

set_clock_groups -asynchronous -group {clk50} -group {*vga_pll|auto_generated|pll1|clk[0]}

set_output_delay -clock [get_clocks {*vga_pll|auto_generated|pll1|clk[0]}] -max 19.861 [get_ports {vga_r[*] ...}]
```

The first line is from the board itself. The rest are from the PLL and VGA drivers. A design can add its own with `Build_inputs.contribute`. [The Quartus project](../reference/quartus-project.md) for more details.

## Simulation first

`Sim` runs the generated top level under Hardcaml's Cyclesim simulator. It drives the pins and applies their polarity, and the power-on reset runs too. See [testing](./testing.md) for details on the simulator.

Parts outside the FPGA have models mimic their behaviour within the simulation. `Sim.attach` adds one, such as an SDRAM chip or the accelerometer on a DE10-lite.
