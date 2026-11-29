![quartzite: Intel/Altera FPGA board support for Hardcaml](docs/img/readme-banner.png)

# quartzite

quartzite provides (some) chip/board support for Intel/Altera FPGAs and their development boards, for [Hardcaml](https://github.com/janestreet/hardcaml). The user writes a design as a Hardcaml circuit against a board interface, and quartzite generates the Verilog top level, generates the Quartus project, finds the Quartus install, compiles the design, and programs the board. It removes the need for the user to manually handle the vendor-specific IDE/tools, and allows them to work in a (mostly) purely OCaml development environment.

## Hardcaml and quartzite

Hardcaml describes hardware circuits in OCaml: signals, interfaces built with `ppx_hardcaml`, cycle-accurate simulation with `Cyclesim`, and Verilog output through `Rtl`. It describes circuits in general, but not any particular board, so a user needs to take the generated Verilog from a Hardcaml project and add it to a Quartus project, manually connecting/adding pin assignments, and programming using Quartus.

quartzite supplies that layer, and builds it on top of Hardcaml's components:

- The board is a module: Each board's pins, clocks, counts and peripherals are an OCaml module. `Design.Make (Board)` gives a design its inputs and outputs as Hardcaml interfaces.
- The top level: The design's circuit is wrapped in a generated top level, that applies each pin's polarity, adds the power-on reset, and joins input, output and output-enable ports into the board's bidirectional pins.
- The Quartus project: The `.qsf`, `.sdc` and `.qpf` files are generated from the board's pin table, together with the constraints and files that drivers add while the design elaborates.
- The board simulator: `Cyclesim` runs the generated top level, so a test can set switches, press keys, and read the LEDs and displays the way a person reads the board. Models of the chips/peripherals on a board (SDRAM, SRAM, the accelerometer, a VGA monitor) also attach to the simulator.
- Device primitives: Hardcaml's `Rtl_attribute` has a `Vivado` module but no Intel equivalent, so quartzite adds the Intel synthesis attributes, the PLL instantiated through `Instantiation`, block RAM and ROM with their `.mif` contents, and the JTAG IP that a design can use to talk to the host.
- The toolchain: quartzite runs the Quartus compile flow, parses its outputted reports for metrics and warnings, fails a build on any warning a project's message policy does not allow, and programs the board over JTAG or writes its configuration flash.

## A design

```ocaml
open Hardcaml
open Signal
open Quartzite

(* A board is an OCaml module. [Design.Make] turns it into the interfaces, the
   simulator, [main] and the helpers a design uses for that board. *)
module Board = Design.Make (Quartzite_de10_lite.De10_lite)
open Board

(* The design's inputs and outputs are Hardcaml interfaces:

     I.t = { clock; clear; other_clocks; switches; buttons; peripherals }
     O.t = { leds; seven_segment; peripherals }

   The widths come from the board: [switches] is [num_switches] bits wide and
   [seven_segment] has [num_seven_segment] displays. [peripherals] holds the parts
   only some boards have, such as [vga] or [sdram]. *)
let create (i : Signal.t I.t) =
  (* The board's primary clock (50 MHz on the DE10-Lite), its power-on reset, and
     the clock's frequency. *)
  let domain = primary_domain i in
  (* One pulse a second, counted while button 0 is not held. *)
  let tick = Utilities.With_domain.strobe_hz ~domain ~hz:1.0 in
  let seconds =
    Utilities.With_domain.free_running_counter
      ~domain
      ~enable:(tick &: ~:(i.buttons.:(0)))
      ~width:8
  in
  (* [empty_output] is the 'idle' state of the board. It turns every output off/idle.
     The design then just sets the ones it drives on top of this idle state. *)
  { empty_output with
    leds = uresize i.switches num_leds
  ; seven_segment =
      Displays.of_alist
        (module Signal)
        ~count:num_seven_segment
        [ 0, Seven_segment.display_hex ~digits:2 seconds ]
  }
;;

let () = main_simple create
```

This design shows the value of the switches on the DE10-lite's red LEDs, and counts up every second and displays the count in hexadecimal on the first two seven-segment displays, pausing while button 0 is held. Because every width and count comes from the board, changing the `Design.Make` line is the only edit that you need to make in order to build the design for another supported board.

If run with no arguments, the program prints the generated Verilog top level. The `-compile` flag compiles it with Quartus, `-program` compiles it and then programs the board over JTAG, and `-flash` compiles it and writes it into the board's configuration flash, so that the board will still run it after a power cycle.

## From design to board

```mermaid
flowchart LR
  subgraph ocaml["OCaml only"]
    design["your design<br/>create : I -> O"] --> make["Design.Make (Board)"]
    make --> sim["the board simulator<br/>dune runtest"]
    make --> emit["Verilog top level<br/>.qsf .sdc .qpf"]
  end
  subgraph quartus["needs Quartus"]
    emit --> compile["Quartus compile<br/>dune build @bitstream"]
    subgraph board["needs a board"]
      fpga["design on FPGA,<br/>until power-off"]
      flash["configuration flash"]
    end
    compile -->|quartzite program| fpga
    compile -->|quartzite flash| flash
  end
```

Writing a design, generating its Verilog and simulating the board need only OCaml and the opam packages.

## Getting started

```sh
# Install on a new Opam switch:
$ opam pin add quartzite git+https://github.com/rates37/quartzite

# Create a new project:
$ quartzite init hello -board de10_lite
wrote hello, a DE10-Lite project, into hello:
  ...
$ cd hello

# Run tests:
$ dune runtest

# Build the bitstream:
$ dune build @bitstream
compiled
  ...
timing
  clk50      fmax 196.58 MHz (restricted 196.58), worst setup 14.913 ns, worst hold 0.156 ns
  ...

# Program the board:
$ quartzite program -sof _build/default/quartus/build/output_files/hello.sof
programmed _build/default/quartus/build/output_files/hello.sof
```

`quartzite init` writes a project containing the design above, tests that simulate the board, and a dune rule that runs Quartus. `dune runtest` runs those tests and prints nothing when they pass, and `dune build @bitstream` runs the full Quartus compile and prints a summary of its resources, timing and warnings. [Installation](docs/user/installation.md) covers installing opam, Quartus and the USB-Blaster driver, and [Your first design](docs/user/first-design.md) walks through this project step by step in more detail, including changing the design and its tests.

## Supported boards

- [Terasic DE10-Lite](docs/boards/de10-lite.md), with a MAX 10 `10M50DAF484C7G` chip: the GPIO and Arduino headers, VGA at 4 bits per colour, 64 MB of SDRAM, and the ADXL345 accelerometer.
- [Terasic DE2-115](docs/boards/de2-115.md), with a Cyclone IV E `EP4CE115F29C7`: the GPIO header, VGA at 8 bits per colour, 128 MB of SDRAM, 2 MB of SRAM, and the green LEDs.

Every board also gives a design its appropriate number of switches, keys, LEDs and seven-segment displays. Adding support for another board with an Intel/Altera FPGA can be added by following [Adding a device or a board](docs/contributing/porting/README.md) (contributions are wanted if you have a currently unsupported board!).

## Examples

[`examples/`](examples/README.md) has some complete example designs, including a game of Pong on a VGA monitor, memory tests, consoles over the JTAG cable, and more. Its README describes each one in detail. The examples in `examples/common/` build for any supported board that has the parts they use, with the board chosen by `BOARD`, e.g., `make -C examples/common/board_tour program BOARD=de2_115`.

## Documentation

[docs/README.md](docs/README.md) is the index, arranged by reader:

- For using quartzite: [installation](docs/user/installation.md), [concepts](docs/user/concepts.md), [your first design](docs/user/first-design.md), [testing](docs/user/testing.md) and [building and programming](docs/user/building-and-programming.md), then a guide for each task or part of a board, such as clocks and PLLs, memories, VGA, SDRAM, host communication and hardware-in-the-loop tests.
- For reference: [the command line](docs/reference/command-line.md), [the Quartus project](docs/reference/quartus-project.md), [checking a compile](docs/reference/checking-a-compile.md) and [compatibility](docs/reference/compatibility.md).
- For contributors (help wanted): [contributing](docs/contributing/README.md), which covers the architecture, the conventions, porting a board and writing a driver.

The API reference is generated from the `.mli` files. Run `dune build @doc` in a checkout of this repository to build locally, and open `_build/default/_doc/_html/index.html`.

## Status

This is version 0.1.0, in which both supported boards build, simulate, compile, program and flash, and features have been checked on a real board. [The status page](docs/status.md) lists each feature and which boards it has been checked on. The API may change between releases, so pin a release tag in a project that depends on this.

## Requirements

- OCaml 5.1 or later
- Hardcaml `>= v0.17.0` and `< v0.18`
- Quartus Prime, to compile and program a design. Lite 18.1 is the main version tested so far
- Linux, or WSL 2 with a Windows install of Quartus. Other platforms might work, but have not been tested extensively

[Compatibility](docs/reference/compatibility.md) lists which Quartus components each feature needs.

## FAQ

- Did you create this project just to avoid having to interact with Quartus?
  - Pretty much

See [FAQ](docs/user/faq.md) for a proper and more comprehensive FAQ.

## Licence

quartzite is released under the MIT licence, which is in [LICENSE](LICENSE).

Three parts of the repository are sourced externally:

- `src/drivers/fonts/vga16.psf`: the VGA text font, taken from Debian's console-setup, under the licence in [src/drivers/fonts/LICENSE](src/drivers/fonts/LICENSE).
- `test/reference/*.qsf`: trimmed pin assignments, taken from Intel's University Program reference projects that ship with Quartus, and used to check the pin tables.
- The image/banner at the top of the README uses a subset of the Chakra Petch font, Copyright 2018 The Chakra Petch Project Authors, under the [SIL Open Font License 1.1](https://openfontlicense.org).

See [CHANGELOG.md](CHANGELOG.md) for releases and [CONTRIBUTING.md](CONTRIBUTING.md) to contribute.
