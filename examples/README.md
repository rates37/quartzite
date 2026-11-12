# Examples

Each directory is a design with a `Makefile`. Running `make -C <dir> program` builds it and programs the board. With a DE10-Lite attached:

```bash
make -C examples/de10_lite/board_tour program
```

Among the other examples, `pixel_clock` derives a 25.175 MHz clock with the PLL, `dimmer` puts a PWM brightness ramp across the LEDs, and `popcount` instantiates a hand-written Verilog module. [Clocks and PLLs](../docs/guides/clocks-and-plls.md), [Buttons and clock domains](../docs/guides/buttons-and-clock-domains.md) and [Existing RTL](../docs/guides/existing-rtl.md) describe them. `jtag_registers` exposes registers and block RAM to a host program over the JTAG cable, and [Host communication](../docs/guides/host-communication.md) describes it.

That configuration lasts until the board loses power. To keep it, write the design into configuration flash instead:

```bash
make -C examples/de10_lite/board_tour flash
```

Flashing is much slower than `program`, and it uses one of a limited number of erase cycles, so it is a separate target and not the default. Which image that means, a `.pof` on MAX 10 or a `.jic` on a Cyclone with an external configuration device, comes from the board's device.

Without a board:

```bash
make -C examples/de10_lite/board_tour verilog   # generated top level, on stdout
make -C examples/de10_lite/board_tour project   # + .qsf / .sdc / .qpf
```

`verilog` is the only target that doesn't need Quartus. The others need a version for the `.qpf`, so without an install, provide one explicitly, e.g.: `make project QUARTUS_VERSION=18.1.0`.

## How an example is laid out

The board tour is laid out like every example:

```
examples/de10_lite/board_tour/
  board_tour.ml     the design, as a library so it can be simulated
  main.ml           the executable, `main_simple create`
  test/             expect tests driving Board.Sim
  Makefile          PROJECT, TARGET, and an include of examples/example.mk
```

The Makefile targets are in [The command line](../docs/reference/command-line.md#the-makefile-targets).
