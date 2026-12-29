# Changelog

## Next Release:

### Breaking changes:

- The HIL register map is now version 3 (`magic` is `0x48494c03`). A new `identity` register is located at `0x08`, and every register after it moves up 4 bytes. `Board_hardware.program` refuses a HIL bitstream built before this change, so rebuild it.
- `Board_hardware.program` returns `` [ `Programmed | `Already_running ] Or_error.t `` instead of `unit Or_error.t`. A caller that used its result as `unit` should bind it with `` let (_ : [ `Programmed | `Already_running ]) = ... `` instead.

- `Adc_intf.S` has a new shape: `I` is a channel and a start, `O` adds `ready`, `create` takes the clock domains and the device, and `pins`, `num_channels` and `clock_range_hz` are gone, with `inputs` and `channel_number` in their place. Its `create` raised before, so only a module implementing it is affected (there were no implementations of it in release 0.1.0).
- `Ufm_intf.S` has a new shape: `I` loses `clock` and `clear`, `O` is `ready`, `readdata`, `readdata_valid`, `finished` and `failed`, and `create` takes the clock domain and the device.
- `Quartzite_max10.Part.t`'s `ufm_sector_pages` is now `ufm_sector_kilobits`. The values are the same.

### Added:

- The MAX 10's on-die ADC: `Device.Adc.create` and `scan` through Intel's Modular ADC IP, `to_millivolts`, `to_celsius`, a simulation model that plays back codes, and `Adc.message_policy`. `De10_lite.arduino_analog` names the channel each Arduino analogue pin reaches, and `De10_lite.arduino_analog_divider` the board's divider.
- `Seven_segment.display_decimal`, a value in decimal across several digits.
- `examples/de10_lite/voltmeter`: the Arduino analogue pins in volts, and the die temperature.
- The MAX 10's user flash: `Device.Ufm.create` through Intel's On-Chip Flash IP, with reads, writes, and sector erases, a simulation model, and `Ufm.message_policy`.

### Changed:

- `-compile`, `-program`, `-flash` and `quartzite compile` run only the Quartus stages whose inputs changed, as Quartus reports them, and print a line naming the stages they skipped. With nothing changed, the report of the last compile is read and checked again. `-force` runs every stage.
- A HIL build has an `identity` register holding 32 bits of a hash of the project's files. `Project.emit_hil` returns the identity, and `Board_hardware.program ~identity` skips programming a board that already runs that build.
- On a board running a HIL build, `leds` and `displays` share one JTAG read until the next input change or `elapse`, so one observation of the LEDs and every display costs one register access instead of one per register.
- `dune build @hardware` compiles in `test_hardware/build/` in the source tree, runs only the Quartus stages whose inputs changed, and does not program a board that already runs the build.

### Fixed:

- `Memory.rom` with one word of contents no longer raises `"[mux] got fewer than 2 inputs"` in a flattened scope, such as a simulation.

## 0.1.0 (2026-11-29)

The first release.

### Every board:

- A design written against the board's own interface, in positive logic, with widths from the board, through `Design.Make`.
- The Verilog top level, the pin wrapper, and the `.qsf`, `.sdc` and `.qpf`, generated from the board. Only the pins a design uses reach the top level.
- A simulator of the whole board, with chip models attached through `Sim.attach`, and VCD output.
- The `quartzite` command line: `init`, compile, program, flash, reports, build gates, baselines, message policies, seed sweeps, `doctor` and the rest. `quartzite version` prints the version, after the OCaml, Hardcaml and Core versions it was built with.
- The PLL, block RAM and ROM through `Memory`, synthesis attributes, and `External_rtl` for Verilog, VHDL and vendor IP.
- `utilization`, Hardcaml's resource estimate for a design, without Quartus.
- A block RAM check on each memory and on the design's memories together, run when the project is emitted and when a simulation is created.
- Host access over the JTAG cable: `Jtag_master`, `Probe` and `Jtag_uart`, with hardware-in-the-loop tests through `dune build @hardware`. A test can reset the design with `reset`, in simulation and on the board, without reprogramming it.
- A ModelSim testbench of the compiled Verilog, through `quartzite simulate`.
- `main` and `main_simple` take `~extra_args` for a design's own command-line flags, and `~project` for a default project name computed from them.
- `Vga.Framebuffer.create_with_status`: the framebuffer's pins, with a frame tick and the vertical blanking taken into the writer's clock domain.
- VGA layers: `Text_mode.layer`, `Framebuffer.layer` and `Vga.Layer` for a picture of your own, combined by `Vga.compose`, which lines up their latencies, and shown by `Vga.of_layer`. `vga_console` draws its text over a band on the bottom row this way.

### DE10-Lite (MAX 10) Specific:

- Switches, keys, LEDs and six seven-segment displays with decimal points.
- Drivers: the GPIO header, the Arduino header's digital pins, VGA at 4 bits per colour, the
  64 MB SDRAM (native, or through Intel's controller), and the ADXL345 accelerometer.
- Flashing into the FPGA's own flash, as a `.pof`.

### DE2-115 (Cyclone IV E) Specific:

- Switches, keys, red and green LEDs, and eight seven-segment displays.
- Drivers: the GPIO header, VGA at 8 bits per colour through the ADV7123, the 128 MB SDRAM
  and the 2 MB SRAM.
- Flashing into the EPCS64, as a `.jic`.
