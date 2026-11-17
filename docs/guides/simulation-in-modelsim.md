# Simulating what is actually built

`Board.Sim` runs the real top level under Cyclesim: pins, key inversion, display packing and power-on reset all in the loop. It is fast and the expect tests in `test/` and under `examples/` use it. It has one major drawback in that Cyclesim has no model of a vendor primitive, so a design that instantiates one does not simulate as the thing Quartus compiles (it can use a separately written model, but this carries no guarantee to be the same as the vendor's IP). For example:

- `Pll.create` substitutes `Pll.Sim` under a flattening scope. `Pll.Sim` has one clock: every output is the reference clock itself. A design that divides a clock by two is simulated as though it is all the same clock
- `Memory.rom` substitutes a registered multiplexer for `altsyncram`

ModelSim-Intel has Intel's own models of both. `Vendor_sim` generates the two files that drive it, and `Toolchain.simulate` runs them. This document covers that, and the VCD a Cyclesim run can write.

---

## Section

1. [A VCD from a cycle simulation](#1-a-vcd-from-a-cycle-simulation)
2. [A ModelSim testbench from the same run](#2-a-modelsim-testbench-from-the-same-run)
3. [Running it](#3-running-it)
4. [What the generated files contain](#4-what-the-generated-files-contain)
5. [What this shows that Cyclesim does not](#5-what-this-shows-that-cyclesim-does-not)

---

## 1. A VCD from a cycle simulation

See [Waveforms](../user/testing.md#waveforms) in Testing.

## 2. A ModelSim testbench from the same run

`Sim.stimulus` returns every change the run made to a top-level input, cycle by cycle. `Vendor_sim.emit` turns that into a testbench and a `.do` script:

```ocaml
let sim = Sim.create ~waves:true design in
Sim.release_reset sim;
Sim.press sim 0;
Sim.cycles sim 500;
Vendor_sim.emit ~dir:"build" ~project:"my_design" (Sim.stimulus sim)
```

That writes `build/my_design_tb.v` and `build/my_design.do` beside the files that `Project.emit` wrote. One test description then drives both simulations: the fast approximate one and the slow accurate one, both written against `Board_intf.Runtime`.

A design that contributed Verilog of its own, through `External_rtl`, passes the files to compile first:

```ocaml
Vendor_sim.emit ~sources:[ "uart_rx.v" ] ~dir ~project (Sim.stimulus sim)
```

## 3. Running it

```bash
quartzite simulate -dir build -project my_design
```

or, from the project directory, `vsim -c -do my_design.do`.

Note: ModelSim-Intel is a separate component of the Quartus installer, so an install may or may not have it. `Toolchain.vsim` looks in
`<quartus root>/../modelsim_ase` first (as as well as `modelsim_ae` and `modelsim`), then the vendor directories `Toolchain.find` searches, newest first, so both layouts work.

PATH is looked at last, which is the opposite of `Toolchain.find`. An installer puts every ModelSim it installs on PATH, so on a machine with two the first one there is whichever was installed first, and an older ModelSim might not have a simulation library for a device a newer Quartus supports.

ModelSim exits 0 on a testbench that failed to compile, so `quartzite simulate` reads the transcript instead: any `** Error` or `** Fatal` line is a failure and the error carries them.

## 4. What the generated files contain

The testbench declares one `reg` per board oscillator and toggles it at half its real period on a 1 ns timescale, so a design reading two clocks gets the real ratio between them:

```verilog
reg clock_50 = 1'b0;
always #10.000 clock_50 = ~clock_50;
reg clock_adc_10 = 1'b0;
always #50.000 clock_adc_10 = ~clock_adc_10;
```

The stimulus is applied in an `initial` block, one statement per change, delayed to the primary-clock cycle the change happened on. A change lands at a falling edge, which leaves it settled at the rising edge the design samples it on, exactly as in the cycle simulation:

```verilog
initial begin
    sw = 10'b0000000000;
    key = 2'b11;
    #5120.000 sw = 10'b0000000001;  // cycle 256
    #2000.000 key = 2'b10;  // cycle 356
    #2000.000 $finish;  // cycle 456
end
```

Cycle 256 is where a stimulus usually starts, as `release_reset` runs the 256 cycles the power-on reset takes.

The `.do` script compiles the generated top level and the testbench into a fresh `work` library, loads the testbench against the precompiled Intel models, writes a VCD of the board's pins and runs to `$finish`. There are two notable lines in it:

### `vlog +initreg+0`

`Reset.power_on` is a counter that relies on every register starting at a known value, which an Intel FPGA gives it at configuration. A Verilog simulator does not: without the flag the counter starts at `x`, the reset never releases, and every output stays `x` for the entire length of the run. `+initreg+0` gives the simulation the same starting state the hardware has.

### `-L`

The simulation libraries are the precompiled Intel models that ship under `modelsim_ase/altera/verilog` and are mapped in ModelSim's own `modelsim.ini`, so nothing has to be built first. `altpll` and `altsyncram` come out of `altera_mf_ver`. The device atomics they expand into come out of the family's library, which is `Family.simulation_library`, e.g., `fiftyfivenm_ver` for MAX 10, `cycloneive_ver` for Cyclone IV E.

The VCD records the board's pins (like `save_vcd` does), so the two files can be opened side by side. `vcd add -r /<project>_tb/dut/*` records the design's own signals as well but at the cost of the internal signals of every vendor model. For one `altpll` that is around 3000 signals and a few hundred megabytes, so use cautiously.

## 5. What this shows that Cyclesim does not

`examples/de10_lite/pixel_clock` derives a 25.175 MHz pixel clock from the board's 50 MHz oscillator and blinks one LED on each domain, both built for the same rate. On a working board the two stay in step.

Under Cyclesim, with `Pll.Sim` standing in for `altpll`, they do not.

The pixel domain's counter is sized for 25.175 MHz and is being clocked at 50 MHz, so it runs twice as fast. Nothing in the cycle simulation can show this.

The same run through ModelSim, against Intel's `altpll`:

```
modelsim  ledr[9] pll locked      asserts at 5170 ns
modelsim  ledr[0] system blinker  toggles every 1000.000 ns
modelsim  ledr[1] pixel blinker   toggles every  993.103 ns
```

The PLL output measures 25.1736 MHz, which is the 145/288 ratio that the `Pll.Config` solved for against the requested 25.175 MHz. The 6.9 ns the blinkers differ by is that ratio's quantisation plus the integer strobe divider.

A ROM is the other case. Under ModelSim, `Memory.rom` is Intel's `altsyncram`, which reads the `.mif` that the project contains. Simulating this with modelsim and Cyclesim, the two simulations agree: a DE10-Lite design driving the LEDs from a 16-word ROM addressed by the switches gave the same `ledr` at every clock edge in both VCDs. vsim prints Warning (vsim-3722), "Missing connection for port", once for each `altsyncram` port the ROM leaves unconnected. These can be ignored.
