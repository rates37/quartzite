# Status

quartzite is in pre-alpha. Each feature below is in one of three states:

- board/works: works, and was checked on that board (if applicable)
- unchecked: written and tested in simulation or against committed Quartus output, but not yet run on that board
- not yet: not written, or written but not usable/stable

A blank cell means the board does not have the part, or is not applicable.

## Building and programming

| Feature                                                       | DE10-Lite      | DE2-115        |
| ------------------------------------------------------------- | -------------- | -------------- |
| `.qsf`, `.sdc`, `.qpf` and the top level, from the board      | board          | board          |
| compile, with the report, build gates and baselines           | board          | board          |
| message policies                                              | board          | board          |
| `program` over JTAG                                           | board          | board          |
| `flash`, and booting from it after a power cycle              | board (`.pof`) | board (`.jic`) |
| `quartzite init`, built and programmed outside the repository | board          | board          |
| `doctor` and `cables`                                         | board          | board          |
| `check`, `sta`, `fit`, `assemble`, `estimate`, `sweep`        | board          | unchecked      |
| `archive` and `clean`                                         | board          | unchecked      |
| finding the board by IDCODE                                   | board          | board          |
| the I/O bank check                                            | board          | board          |
| only the pins a design uses on the top level                  | board          | board          |

## Designs

| Feature                                                            | DE10-Lite | DE2-115   |
| ------------------------------------------------------------------ | --------- | --------- |
| switches, keys, LEDs and seven-segment displays                    | board     | board     |
| the green LEDs                                                     |           | board     |
| the power-on reset                                                 | board     | board     |
| `Utilities`: debounce, edges, pulse stretching, PWM, synchronisers | board     | unchecked |
| the PLL and PLL domains                                            | board     | board     |
| `Memory`: block RAM and ROM                                        | board     | board     |
| true dual-port memory                                              | not yet   | not yet   |
| synthesis attributes                                               | board     | unchecked |
| `External_rtl`: Verilog, VHDL and vendor IP                        | board     | unchecked |
| `Compile_settings`                                                 | board     | unchecked |

## Simulation

| Feature                                                      | DE10-Lite | DE2-115 |
| ------------------------------------------------------------ | --------- | ------- |
| the board simulator                                          | works     | works   |
| VCD output                                                   | works     | works   |
| `quartzite simulate`: a ModelSim run of the compiled Verilog | works     | works   |

## Peripherals

| Feature                           | DE10-Lite | DE2-115   |
| --------------------------------- | --------- | --------- |
| GPIO header                       | board     | board     |
| Arduino header, digital pins      | board     |           |
| VGA: colour bars                  | board     | board     |
| VGA: text console                 | board     | board     |
| VGA: framebuffer                  | unchecked | unchecked |
| VGA: layers, `compose`            | board     | board     |
| SDRAM, native controller          | board     | board     |
| SDRAM, Intel's controller         | board     | unchecked |
| SRAM                              |           | board     |
| ADXL345 accelerometer             | board     |           |
| the ADC                           | not yet   |           |
| the user flash                    | not yet   |           |
| flash, Ethernet, audio, LCD, HSMC |           | not yet   |

## Host communication

| Feature                                                        | DE10-Lite | DE2-115 |
| -------------------------------------------------------------- | --------- | ------- |
| `Jtag_master`: register reads and writes from OCaml            | board     | board   |
| `Probe`: In-System Sources and Probes                          | board     | board   |
| `Jtag_uart` and `quartzite terminal`                           | board     | board   |
| hardware-in-the-loop tests, `dune build @hardware`             | board     | board   |
| Avalon `Register_file` behind a Platform Designer interconnect | board     | board   |
| Platform Designer systems and Nios II                          | not yet   | not yet |
