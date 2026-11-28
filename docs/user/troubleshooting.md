# Troubleshooting

Find the symptom, then read the cause and the fix. Start with `quartzite doctor`: it checks the Quartus install, whether Quartus can build in the current directory, and the JTAG chain, which settles most of the first two sections. If making a bug report, paste its output.

## Installing / Setup:

### `quartzite doctor` says `quartus not found`:

Cause: Quartus is not in any place quartzite searches. It prints the list of places it looked.

Fix: set `QUARTUS_ROOTDIR` to the install, e.g., `/mnt/c/intelFPGA_lite/18.1`, or pass `-quartus-root DIR`. See [Installation](installation.md#install-quartus).

### quartzite skips a directory that looks like a Quartus install

Cause: the directory has no Quartus in it. On Windows, `C:\intelFPGA\18.1` and `C:\intelFPGA_lite\18.1` are separate installs, and usually only one usually contains Quartus. The other might hold only ModelSim. quartzite checks for `quartus_sh` and does not trust the directory name.

Fix: none needed if `doctor` found the right one. Otherwise point `-quartus-root` at the one with `quartus/bin64/quartus_sh.exe` in it.

### `dune` or `quartzite`: command not found

Cause: the opam switch is not loaded in this shell.

Fix: `eval $(opam env)`. Check [Installation](installation.md) to ensure you followed the steps correctly.

## The board and the cable

### `quartzite cables` prints `no cables attached`, or `doctor` says `none attached`

Cause: `jtagconfig` printed "No JTAG hardware available". The board is unplugged, off, or its driver is missing.

Fix: plug the USB cable into the board's USB-Blaster port, power the board on, and check the USB-Blaster driver is installed. Otherwise you may have a faulty board/cable, check they work with a regular Quartus project.

### `jtagconfig` reports "JTAG chain broken" or "Unable to read device chain"

Cause: the first read after the board is plugged in or powered on sometimes fails.

Fix: quartzite retries this itself. If it persists, run `jtagconfig` again, then unplug and replug the cable.

### `program` fails with `Error (213019): Can't scan JTAG chain. Error code 87

Cause: the first programming attempt right after a power cycle can fail this way.

Fix: run the same command again.

### `program` says no device on the chain has the board's IDCODE

Cause: a different board is plugged in from the one the design was built for, or the board is off.

Fix: the error lists what is on the chain. Build for that board, or plug in the right board. With two boards of the same kind, pick one with `-cable`. See [Building and programming](building-and-programming.md#more-than-one-board-or-cable).

## Building

### The build stops with "A Windows Quartus install cannot build in a directory outside /mnt/"

Cause: a Windows program cannot open a path on the Linux side of WSL, such as `/home/you/project`. Without this check, the fitter fails hundreds of lines into its log on a file it cannot open.

Fix: move the project under `/mnt/c/...`. `quartzite doctor -dir DIR` says whether Quartus can build in `DIR`. See [Quartus and WSL](../reference/quartus-and-wsl.md#wsl).

### The build fails with "Quartus produced messages the policy fails on"

Cause: the design has a message policy, and Quartus printed a warning the policy does not allow. This is the policy working: something new happened.

Fix: the error lists each message, its code under `codes`, and a reason if a rule promoted it to an error:

```
("Quartus produced messages the policy fails on"
 (((message
    ((severity Warning) (code 15610) (symbol WCUT_CUT_UNNECESSARY_INPUT_PIN)
     (tool "Design Software")
     (text "No output dependent on input pin \"clock2_50\"")))
   ...))
 (codes (15610))
 (hint "look each code up in Intel's message list, then either fix the design or add a [Message_policy.allow] rule for it saying why it is acceptable"))
```

Look up the code. If the message points at a real problem, fix the design. If it is expected or you don't care about it, add `Message_policy.allow CODE ~because:"..."` to the design's policy. See [Building and programming](building-and-programming.md#warnings).

### The summary shows a negative `worst setup` or `worst hold`

Cause: timing is not met. A path takes longer than one period of its clock, usually because a clock is faster than the design allows, or there is too much logic between two registers.

Fix: lower the clock, or add a register partway through the long path. The summary's `worst paths` names the registers at each end. See [Building and programming](building-and-programming.md#reading-the-result).

### `Error (169026)`: a pin's I/O standard is incompatible with its I/O bank

Cause: two pins in the same I/O bank asked for different voltages, e.g., one 2.5 V pin in a 3.3 V bank. Every pin in a bank shares one supply. quartzite checks this for every board pin before Quartus runs, so it appears only with assignments added by hand.

Fix: give the pin the bank's standard. `quartzite pins -board <id>` shows each pin's bank and standard.

### `Error (12006)`: a node instance instantiates an undefined entity

Cause: the design instantiates a Verilog or VHDL module whose source is not in the project.

Fix: use `External_rtl`, which instantiates the module and adds its file to the project in one declaration. See [Existing RTL](../guides/existing-rtl.md).

### `Error (125080)`: Can't open project, the settings file contains errors

Cause: a hand-added `.qsf` assignment has a misspelled name or value.

Fix: the errors before it give the line. Use `Compile_settings` for compile settings, so the names come from OCaml and cannot be misspelled or incorrect.

## On the board

### The board loses the design when powered off

Cause: `program` lasts until power is lost.

Fix: `quartzite flash` writes it into the configuration flash. Note: most boards have a limited number of flash-erase cycles so use sparingly to maximise the lifetime of the board.

## Simulation and the board disagree

### A design works in simulation and fails on the board

| Possible Cause                                                                               | Fix                                                                                                                                                                            |
| -------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| an input from outside the clock, such as a GPIO pin or a key, is used without a synchroniser | pass it through `Utilities.synchronizer`. See [Buttons and clock domains](../guides/buttons-and-clock-domains.md)                                                              |
| a signal crosses between clocks without a synchroniser                                       | the simulator runs every clock as one, so it cannot show this. Synchronise the bit, or cross through a memory or a FIFO                                                        |
| a PLL domain's reset                                                                         | the simulated PLL locks after a fixed number of cycles, and a real one after a time of its own. Do not assume a PLL domain and the primary domain leave reset in a fixed order |
| a PLL divides or multiplies the clock                                                        | the simulator runs every PLL output at the reference clock. Use [ModelSim](../guides/simulation-in-modelsim.md) for the real frequencies                                       |
| timing is not met                                                                            | check the compile summary's `timing` line                                                                                                                                      |

### A test takes forever

Cause: it simulates the board's real clock. A second at 50 MHz is 50 million cycles.

Fix: build the design and the simulator with a slower clock through `?spec`. See [Testing](testing.md#the-board-simulator).

### A chip model raises in a test

Cause: the design broke a rule of the part, such as an SDRAM timing gap.

Fix: the message names the rule and the cycle. The peripheral's guide explains each check.

## Still stuck

Open an issue with the board, the Quartus version, the operating system, the command you ran and its full output, and the output of `quartzite version` and `quartzite doctor`, and as much other information that may be useful. No guarantees for how much support can be provided but I'll do my best.
