# Repository layout

## Directories

| Directory                  | Description                                                                                                                                                                    |
| -------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `dune-project`             | package metadata and dependencies                                                                                                                                              |
| `src/core/`                | library `quartzite`: board and device interfaces, pins, constraints, the top level, the toolchain, reports, simulation                                                         |
| `src/devices/max10/`       | library `quartzite.max10`: the MAX 10 family and its parts                                                                                                                     |
| `src/devices/cyclone4/`    | library `quartzite.cyclone4`: the Cyclone IV E family and its parts                                                                                                            |
| `src/drivers/`             | library `quartzite.drivers`: the drivers boards share, each with a simulation model                                                                                            |
| `src/boards/<board>/`      | library `quartzite.<board>`: one board's pin table, clocks and peripherals                                                                                                     |
| `bin/`                     | the `quartzite` command line. The commands are in the private library `quartzite_cli`, and the list of boards, shared with the examples, is `bin/boards/`                      |
| `templates/`               | the project `quartzite init` writes, embedded into the binary by `bin/dune`                                                                                                    |
| `examples/common/<name>/`  | runnable designs for any supported board, picked with `BOARD=`                                                                                                                 |
| `examples/<board>/<name>/` | runnable designs written for one board                                                                                                                                         |
| `test/`                    | the library's tests, one inline-test library                                                                                                                                   |
| `test/golden/`             | the generated files for each board, compared on every test run                                                                                                                 |
| `test/reference/`          | committed Quartus output and vendor files the tests read                                                                                                                       |
| `test_hardware/`           | hardware-in-the-loop tests, run by `dune build @hardware` with a board attached                                                                                                |
| `tools/`                   | generators run by hand for committed data: `extract_banks.ml` for a device's I/O bank map, `gen_font.ml` for the VGA font. `bench.sh` times the build, the tests and a compile |
| `docs/`                    | the documentation, indexed by `docs/README.md`                                                                                                                                 |
| `.github/`                 | the issue forms (bug report, board request) and the pull request template                                                                                                      |

## `src/core`

| Module                                  | Description                                                                                                                                     |
| --------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------- |
| `board_intf.ml`                         | `Basic` (what a board author writes), `S` (what `Board.Make` produces), `Runtime` (what you can do to a running board)                          |
| `board.ml`                              | `Board.Make`, which derives `Pins.all`/`groups`, checks invariants at link time                                                                 |
| `device_intf.ml`                        | what differs between FPGA devices. possibly absent features are `option`                                                                        |
| `peripheral.ml`                         | `Peripheral.S` and `Peripheral.None`                                                                                                            |
| `pin.ml`, `io_standard.ml`              | one pin assignment, and `.qsf` spellings                                                                                                        |
| `clock.ml`, `family.ml`, `block_ram.ml` | small data types boards populate                                                                                                                |
| `seven_segment.ml`                      | glyph encode and decode, `display_hex`, `display_decimal`, and `to_char` for tests                                                                                 |
| `displays.ml`                           | places glyphs on a board's digits and blanks the rest                                                                                           |
| `constraints.ml`                        | `.qsf` / `.sdc` / `.qpf` generation, generic over a board                                                                                       |
| `user_application.ml`                   | the interface designs are written against                                                                                                       |
| `rtl_generator.ml`                      | the physical top level: pin names, polarity, power-on reset                                                                                     |
| `tristate_wrapper.ml`                   | the Verilog module around the top level that Quartus compiles: `inout` pins from input, output and output-enable ports                          |
| `core_port.ml`                          | ports a design adds to the top level beyond the board's, for a module in the wrapper                                                            |
| `wrapper_instance.ml`                   | a module, such as a vendor IP with an `inout`, that the pin wrapper instantiates beside the core                                                |
| `port_usage.ml`                         | which input bits an elaborated circuit reads, and which output bits are constants                                                               |
| `project.ml`                            | `emit`, and the standard `main` that the examples use                                                                                           |
| `build_flow.ml`                         | compile, apply the message policy, program or flash, behind both front ends                                                                     |
| `design.ml`                             | `Design.Make`, one functor giving a design everything for its board                                                                             |
| `toolchain.ml`                          | find and drive Quartus                                                                                                                          |
| `directory_tree.ml`                     | private: recursive delete and copy, for the seed sweep                                                                                          |
| `report.ml`                             | parse `.sta.rpt` and `.fit.rpt`, and check a compile against a message policy                                                                   |
| `quartus_message.ml`                    | parse the structured `db/*.qmsg` messages: severity, code, tool, text                                                                           |
| `message_policy.ml`                     | what a project does with each message: the severity floor, and a rule per code with reason                                                      |
| `board_sim.ml`                          | simulate the whole board through the real top level                                                                                             |
| `utilities.ml`                          | `free_running_counter`, `strobe`, `register_chain` and the rest of the helpers designs reach through `Design.Make`                              |
| `reset.ml`                              | `power_on` for an oscillator domain, `synchronize` for a PLL domain                                                                             |
| `pll.ml`, `attribute.ml`                | the altpll and synthesis-attribute implementations, each applied once per device library                                                        |
| `avalon.ml`, `avalon_intf.ml`           | Avalon-MM and Avalon-ST interfaces, the `Register_file` slave, and `Sim_master` for testbenches                                                 |
| `system_console.ml`                     | one long-lived system-console process, with sentinel-delimited replies                                                                          |
| `jtag_master.ml`                        | `altera_jtag_avalon_master` in a generated `.qsys`, and host reads and writes through `System_console`                                          |
| `probe.ml`                              | In-System Sources and Probes, the manifest under `probes/`, and the host side over system-console's `issp` service                              |
| `jtag_uart.ml`                          | `altera_avalon_jtag_uart` driven by a polling state machine, its Hardcaml `Model`, and `nios2-terminal`                                         |
| `hil.ml`                                | the hardware-in-the-loop harness a `-hil` build wraps the design in                                                                             |
| `board_hardware.ml`                     | `Board_intf.Runtime` on a real board running a HIL build                                                                                        |
| `*_intf.ml`                             | `pll_intf`, `attribute_intf`, `adc_intf`, `ufm_intf`: signatures only, with the implementations of the first two in `pll.ml` and `attribute.ml` |

The library has no `quartzite.ml`. Dune generates it, and every module in `src/core` is public as `Quartzite.<Module>` unless `src/core/dune` lists it in `(private_modules ...)`. `directory_tree.ml` is the one private module.

## `src/drivers`

Each driver names no board, and each has a simulation model a test attaches through `Board_sim`.

| File                      | Purpose                                                                                                                   |
| ------------------------- | ------------------------------------------------------------------------------------------------------------------------- |
| `gpio.ml`                 | the GPIO header: per-pin direction, pull-ups, and `Sim`, jumpers and outside drivers                                      |
| `vga_timing.ml`           | VESA video modes and the PLL config for a mode's pixel clock                                                              |
| `vga_pixel_clock.ml`      | a video mode's pixel clock from the PLL, with its clock groups                                                            |
| `vga.ml`                  | the VGA connector: raster, DAC (`Resistor_ladder`, `Adv7123`), and `Sim`, a monitor that writes frames as PPM             |
| `vga_text_mode.ml`        | text from a character buffer, scrolling, and `Console`, bytes in                                                          |
| `vga_framebuffer.ml`      | a paletted picture in block RAM, checked against the device's capacity                                                    |
| `sdram.ml`                | an SDRAM controller, its PLL clocks and constraints, `Intel`, the same through Intel's IP in the pin wrapper, and `Model` |
| `sram.ml`                 | an asynchronous SRAM controller with max and min delay constraints, and `Model`                                           |
| `adxl345.ml`              | the ADXL345 accelerometer: the init writes, then a 6-byte read on each DATA_READY                                         |
| `adxl345_model.ml`        | the ADXL345 for simulation: register file, SPI mode 3 decoding, rule checks and a transaction log                         |
| `internal/spi_master.ml`  | a byte-at-a-time SPI master in mode 3, private to the library (`private_modules`)                                         |
| `internal/pin_check.ml`   | the check each driver runs on its pin table when applied, private to the library                                          |
| `internal/width_check.ml` | the width check a driver runs on an interface a design passes it, private to the library                                  |
| `font_8x16.ml`            | generated at build time from `fonts/vga16.psf` by `tools/gen_font.ml`                                                     |

## `src/devices/<family>`

| File                     | Description                                                         |
| ------------------------ | ------------------------------------------------------------------- |
| `part.ml`                | each part in the family: its resources and block RAM                |
| `device.ml`              | `Device.Make`: what the family has, such as an ADC or user flash    |
| `device_<part>.ml`       | one part, one application of the family's functor                   |
| `pll.ml`, `attribute.ml` | the core PLL and attribute implementations, applied for this family |
| `banks_<package>.ml`     | the pin-to-I/O-bank map, generated by `tools/extract_banks.ml`      |
| `adc.ml`, `ufm.ml`       | the MAX 10's ADC, and its user flash, whose `create` raises for now |

## `src/boards/<board>`

| File             | Description                                                            |
| ---------------- | ---------------------------------------------------------------------- |
| `pins.ml`        | the pin table, from Intel's reference project for the board            |
| `clocks.ml`      | the clock inputs and their frequencies                                 |
| `peripherals.ml` | the drivers applied to the board's parts, bundled as one `Peripherals` |
| `<board>.ml`     | the board: counts, polarity, the device, through `Board.Make`          |
