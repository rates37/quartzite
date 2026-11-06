# Glossary

Common terms for Quartus, Hardcaml, and quartzite.

## Quartus and FPGA terms

| Term                       | Meaning                                                                                                                                     |
| -------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------- |
| `.qpf`                     | the Quartus project file. Names the project and the Quartus version                                                                         |
| `.qsf`                     | the Quartus settings file: the device, the source files, each pin's location and I/O standard, and compile settings. quartzite generates it |
| `.sdc`                     | the timing constraints, in Synopsys Design Constraints format: the clocks, and how much time each path has. quartzite generates it          |
| `.sof`                     | the SRAM object file: the bitstream `program` loads over JTAG. Lost at power-off                                                            |
| `.pof`                     | the programmer object file: the image for a MAX 10's own flash, written by `flash`                                                          |
| `.jic`                     | the JTAG indirect configuration file: the image for an external flash chip such as a Cyclone IV board's EPCS64, written by `flash`          |
| `.qar`                     | a Quartus archive: the project and its sources in one file, from `quartzite archive`                                                        |
| `.mif`                     | a memory initialisation file: the starting contents of a block RAM                                                                          |
| analysis and synthesis     | the first compile stage (`quartus_map`): turns the Verilog into a netlist. `quartzite check` runs it alone                                  |
| fitter                     | the second stage (`quartus_fit`): places the netlist on the FPGA and routes it. The slow one                                                |
| TimeQuest, Timing Analyzer | the third stage (`quartus_sta`): checks every path against the `.sdc`                                                                       |
| assembler                  | the last stage (`quartus_asm`): writes the `.sof`                                                                                           |
| slack                      | how much time a path has to spare. Negative slack means timing is not met                                                                   |
| setup, hold                | the two timing checks: data arriving early enough before a clock event (setup) and staying long enough after it (hold)                      |
| Fmax                       | the fastest a clock could run with the current placement                                                                                    |
| corner                     | one combination of voltage and temperature the timing is checked at, e.g., `Slow 1200mV 85C`                                                |
| logic element (LE)         | the FPGA's basic logic cell: a lookup table and a register                                                                                  |
| M9K                        | a 9-kilobit block RAM on MAX 10 and Cyclone IV                                                                                              |
| I/O bank                   | a group of pins sharing one supply voltage. Every pin in a bank must use a compatible I/O standard                                          |
| I/O standard               | a pin's voltage and signalling, e.g., `3.3-V LVTTL`                                                                                         |
| PLL                        | a phase-locked loop: makes new clock frequencies from a board's oscillator                                                                  |
| megafunction, IP           | a block Intel provides, such as `altpll` or `altsyncram`, instantiated by name                                                              |
| Platform Designer          | Quartus' tool for generating systems of Intel IP, formerly Qsys. quartzite uses it for some JTAG IP                                         |
| JTAG                       | the interface the board's cable uses to program the FPGA and talk to a running design                                                       |
| USB-Blaster                | Intel's USB-to-JTAG cable, built into the supported boards                                                                                  |
| JTAG chain                 | the devices on one cable, in order                                                                                                          |
| IDCODE                     | the number each device on a JTAG chain reports, identifying the part. `program` finds a board using it                                      |
| `jtagconfig`               | the Quartus tool that lists cables and their chains. `quartzite cables` runs it                                                             |
| system-console             | Quartus' tool for talking to a running design over JTAG. quartzite drives it for `Jtag_master` and `Probe`                                  |
| message code               | the number Quartus gives each kind of message, e.g., `Warning (13410)`. A message policy works by code                                      |

## Hardcaml / OCaml terms

| Term            | Meaning                                                                                                                     |
| --------------- | --------------------------------------------------------------------------------------------------------------------------- |
| `Signal.t`      | a wire or a register in a circuit being built. Operators such as `+:` and `&:` build logic                                  |
| `Bits.t`        | a constant value of some width, as a simulation reads it                                                                    |
| `Interface`     | a record of signals with a name and width for each field, such as a design's `I` and `O`. `[@@deriving hardcaml]` makes one |
| elaboration     | running the OCaml that builds the circuit. Errors like width errors are raised here                                         |
| `Scope.t`       | the naming context passed while building a circuit. Needed to build hierarchy, PLLs and some drivers                        |
| `Always`        | Hardcaml's way to write registers and state machines as assignments, similar to a Verilog `always` block                    |
| `reg`, `reg_fb` | a register, and a register whose next value is a function of its own value                                                  |
| `Reg_spec.t`    | a register's clock and clear                                                                                                |
| `Cyclesim`      | Hardcaml's cycle-accurate simulator. `Sim` runs the board's top level in it                                                 |
| expect test     | a test that prints, with the expected output written in the test file. `ppx_expect` runs it                                 |
| `dune promote`  | copies a test's new output into the file, after a change that was meant to change it                                        |
| functor         | an OCaml module that takes a module, e.g., `Design.Make (Board)`                                                            |
| `.mli`          | an OCaml interface file. In quartzite it also holds a module's documentation and API docs are built from it                 |

## quartzite terms

| Term           | Meaning                                                                                                               |
| -------------- | --------------------------------------------------------------------------------------------------------------------- |
| board module   | the OCaml module for one board: its pins, clocks, counts and peripherals                                              |
| peripheral     | a part on the board other than the switches, keys, LEDs and displays, reached through `peripherals`                   |
| top level      | the generated Verilog module with a port for every board pin, polarity applied                                        |
| pin wrapper    | the generated `<board>_top_pads.v` that Quartus compiles: only the pins a design uses, with bidirectional pins joined |
| domain         | a clock, its reset and its frequency together, as a `Domain.t`                                                        |
| contribution   | something a driver adds to the Quartus project while the design is built, through `Build_inputs`                      |
| message policy | the rules for which Quartus messages a build allows, hides or fails on                                                |
| HIL            | hardware-in-the-loop: the ability to run the same test against the simulator and a real board                         |
