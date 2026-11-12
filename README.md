# quartzite

This library/tool provides Intel/Altera FPGA and development board support for [Hardcaml](https://github.com/janestreet/hardcaml). It allows you to write a Hardcaml design for an interface whose widths come from the board. quartzite generates the Verilog top level an accompanying Quartus project, locates the system's Quartus install, compiles, and programs the board. It currently supports the Terasic DE10-lite and DE2-115 boards ([full board list](docs/boards/README.md)), and their corresponding FPGA's.

```ocaml
open Hardcaml
open Signal
open Quartzite

module Board = Design.Make (Quartzite_de10_lite.De10_lite)
open Board

let create (i : Signal.t I.t) = { empty_output with leds = uresize i.switches num_leds }

let () = main_simple create
```

The snippet above is a complete design that displays the value of the DE10-lite's switches on the board's red LEDs. When run with no arguments it prints the generated Verilog top level. Using the `-compile` flag compiles it using Quartus, and using `-program` will flash the board.

## Current Status: early alpha

Both boards build, simulate, compile, program, and flash. Support for VGA, SDRAM, SRAM, GPIO, accelerometer, and host communication via JTAG have all been tested. The [Status Tracker](docs/status.md) is a full list of what does/doesn't work yet.

* [Get Started](docs/user/installation.md)
* [Supported Boards](docs/boards/README.md)
* [Contribute (help wanted!)](docs/contributing/README.md)
* [For user docs (you just want to use quartzite with one of the supported boards/chips)](docs/user/)

## Requirements

- OCaml 5.1 or later
- Hardcaml v0.17
- Quartus. (Only tested with Prime Lite 18.1 so far). It is just needed to compile and program. Generating Verilog and simulating boards will work without it
- Linux or WSL 2 (with a Windows install of Quartus). Hasn't been tested on other platforms yet

## Licence

MIT. See [LICENSE](LICENSE).

Two parts of the repository are sourced externally:

- `src/drivers/fonts/vga16.psf`: the VGA text font. Taken from Debian's console-setup, under the licence in [src/drivers/fonts/LICENSE](src/drivers/fonts/LICENSE).
- `test/reference/*.qsf`: a trimmed set of pin assignments. Taken from Intel's University Program reference projects that ship with Quartus. Used to check the pin tables.

See [CHANGELOG.md](CHANGELOG.md) for releases and [CONTRIBUTING.md](CONTRIBUTING.md) to contribute.
