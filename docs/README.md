# Documentation

## Using quartzite

Recommended reading order:

1. [Installation](user/installation.md): what you need, how to install it
2. [Concepts](user/concepts.md): what a design is, what the board gives it, general concepts
3. [Your first design](user/first-design.md): how to implement a design of your own
4. [Testing](user/testing.md): using the board simulator, various part models and waveforms
5. [Building and programming](user/building-and-programming.md): compiling, programming, flashing, and interpreting the result

[Troubleshooting](user/troubleshooting.md) and [FAQ](user/faq.md).

By task:

- [Clocks and PLLs](guides/clocks-and-plls.md): the other clock inputs, deriving a clock
- [Buttons and clock domains](guides/buttons-and-clock-domains.md): `Utilities` helpers, timing in wall-clock units, crossing clock domains
- [Seven-segment displays](guides/displays.md): how to use the HEX displays
- [Memories](guides/memories.md): block RAM and ROMs
- [GPIO and headers](guides/gpio-and-headers.md): the GPIO and Arduino headers
- [VGA](guides/vga.md)
- [SDRAM](guides/sdram.md)
- [SRAM](guides/sram.md)
- [The accelerometer](guides/accelerometer.md): the ADXL345
- [The on-die ADC](guides/adc.md): the MAX 10's ADC, voltages and the die temperature
- [The user flash](guides/user-flash.md): the MAX 10's on-die flash, for data that survives a power cycle
- [Existing RTL](guides/existing-rtl.md): incorporating existing Verilog / VHDL and vendor IP into a design
- [Host communication](guides/host-communication.md): console and probes over the JTAG cable
- [Host communication: advanced](guides/host-communication-advanced.md): more details on the host-device communication
- [Simulation in ModelSim](guides/simulation-in-modelsim.md): generating a VCD, and ModelSim testbenches of the Verilog Quartus compiles
- [Hardware-in-the-loop tests](guides/hardware-in-the-loop.md): running the same test against the simulator and a real board

[The supported boards](boards/README.md) with a page for each.

## Reference

- [The command line](reference/command-line.md): every `quartzite` command and flag
- [The Quartus project](reference/quartus-project.md): attributes, files and assignments a design adds, timing constraints
- [Checking a compile](reference/checking-a-compile.md): the report, build gates, baselines, warnings, pins and I/O banks
- [Quartus and WSL](reference/quartus-and-wsl.md): where quartzite finds Quartus, and the rules for a Windows install under WSL
- [Compatibility](reference/compatibility.md): the versions and operating systems tested, which Quartus components each feature needs
- [Glossary](reference/glossary.md): Quartus terms for Hardcaml users, Hardcaml terms for Quartus users, common terminology

The API reference is built from the `.mli` files. Build it locally:

```bash
dune build @doc      # then open _build/default/_doc/_html/index.html
```

## Contributing

- [Contributing](contributing/README.md): what is wanted, the scope rule, the dev process
- [Architecture](contributing/architecture.md): layers of the library, how the pieces fit together
- [Conventions](contributing/conventions.md): code, errors, `.mli` files, writing style, docs, checklist before a PR
- [Testing the library](contributing/testing-the-library.md): the board suite, goldens, fixtures and hardware tests
- [Repository layout](contributing/repo-layout.md): each directory and module
- [Adding a device or a board](contributing/porting/README.md): end to end process for adding support for a new chip / dev board
- [Writing a driver](contributing/writing-a-driver.md): a part on a board, with its model, when to use Intel IP
