# Examples

Each directory is a design with a `Makefile`. Running `make -C <dir> program` builds it and programs the board. With a DE10-Lite attached:

```bash
make -C examples/common/board_tour program
```

## Choosing the board

The examples in `common/` build for any supported board that has the parts they use. `BOARD` picks the board, with an id as `quartzite boards` prints it. With `BOARD` unset, the board is the DE10-Lite:

```bash
make -C examples/common/board_tour program BOARD=de2_115
```

Each board's project goes in its own directory, `build/<board>/`, so building for one board leaves the other's in place. An example that uses a part, such as VGA, reaches it as a module of the board's `Peripherals`, so building it for a board without that part fails to compile.

The examples in `de10_lite/` and `de2_115/` are written for that one board, and `BOARD` does not change them.

## The examples

| Example | Board | What it shows |
| --- | --- | --- |
| [`common/board_tour`](common/board_tour) | any | a scanner on the LEDs, the switches on the displays and a seconds counter, from the board's counts |
| [`common/reaction_timer`](common/reaction_timer) | any with four displays | a reaction timer and a stopwatch, counted in decimal on the displays |
| [`common/jtag_console`](common/jtag_console) | any | a text console to the host over the JTAG cable, with no CPU |
| [`common/jtag_registers`](common/jtag_registers) | any | registers and block RAM the host reads and writes over JTAG |
| [`common/probe_counter`](common/probe_counter) | any | a counter read and controlled from the host with In-System Sources and Probes |
| [`common/gpio_loopback`](common/gpio_loopback) | any with a GPIO header | a loopback through the header with one jumper |
| [`common/vga_bars`](common/vga_bars) | any with VGA | colour bars at 640x480 |
| [`common/vga_console`](common/vga_console) | any with VGA | a text console on a monitor, typed into from the host |
| [`common/vga_trails`](common/vga_trails) | any with VGA | a pen bouncing round a framebuffer, with a crosshair layer over it |
| [`common/pong`](common/pong) | any with VGA and four displays | Pong against a bot built in hardware, drawn with no framebuffer. See its [README](common/pong/README.md) |
| [`de10_lite/dimmer`](de10_lite/dimmer) | DE10-Lite | a PWM brightness ramp across the LEDs |
| [`de10_lite/pixel_clock`](de10_lite/pixel_clock) | DE10-Lite | a 25.175 MHz clock from the PLL |
| [`de10_lite/persistent`](de10_lite/persistent) | DE10-Lite | a value saved from the switches that survives a power cycle, in the on-die user flash |
| [`de10_lite/popcount`](de10_lite/popcount) | DE10-Lite | a design whose logic is a hand-written Verilog module |
| [`de10_lite/tilt_meter`](de10_lite/tilt_meter) | DE10-Lite | a level on the LEDs from the accelerometer |
| [`de10_lite/voltmeter`](de10_lite/voltmeter) | DE10-Lite | the Arduino analogue pins in volts and the die temperature, from the on-die ADC |
| [`de10_lite/sdram_test`](de10_lite/sdram_test) | DE10-Lite | every word of the SDRAM written and read back, with the native or Intel controller |
| [`de2_115/sdram_test`](de2_115/sdram_test) | DE2-115 | every word of the SDRAM written and read back |
| [`de2_115/sram_test`](de2_115/sram_test) | DE2-115 | every word of the SRAM written and read back |

[`memory_walk`](memory_walk) is the library the memory tests share, not an example.

[Clocks and PLLs](../docs/guides/clocks-and-plls.md), [Buttons and clock domains](../docs/guides/buttons-and-clock-domains.md) and [Existing RTL](../docs/guides/existing-rtl.md) describe `pixel_clock`, `dimmer` and `popcount`. [Host communication](../docs/guides/host-communication.md) describes the JTAG examples.

## Keeping a design on the board

A programmed configuration lasts until the board loses power. To keep it, write the design into configuration flash instead:

```bash
make -C examples/common/board_tour flash
```

Flashing is much slower than `program`, and it uses one of a limited number of erase cycles, so it is a separate target and not the default. Which image that means, a `.pof` on MAX 10 or a `.jic` on a Cyclone with an external configuration device, comes from the board's device.

## Without a board

```bash
make -C examples/common/board_tour verilog   # generated top level, on stdout
make -C examples/common/board_tour project   # + .qsf / .sdc / .qpf
```

`verilog` is the only target that doesn't need Quartus. The others need a version for the `.qpf`, so without an install, provide one explicitly, e.g.: `make project QUARTUS_VERSION=18.1.0`.

## How an example is laid out

The board tour is laid out like every example in `common/`:

```
examples/common/board_tour/
  board_tour.ml     the design, as a library so it can be simulated
  main.ml           the executable, `main_simple create`
  test/             expect tests driving Board.Sim
  dune              the library, the executable, and the rule that writes target.ml
  Makefile          PROJECT, TARGET, ANY_BOARD, and an include of examples/example.mk
```

The design names its board once, as `Design.Make (Target.Board)`. `target.ml` is not in the directory: dune writes it from `BOARD` as one line, e.g., `module Board = Quartzite_de2_115.De2_115`. The board ids and their modules come from the same list the `quartzite` command line uses, `bin/boards/quartzite_boards.ml`, so a board added there can build every example in `common/`.

`dune runtest` runs the tests for the board in `BOARD`, the DE10-Lite when it is unset. Some print what the board shows, e.g., an LED bank of the board's width, so their expected output holds for the DE10-Lite only.

An example in `de10_lite/` or `de2_115/` names its board module directly and has no `target.ml`.

The Makefile targets are in [The command line](../docs/reference/command-line.md#an-examples-executable).
