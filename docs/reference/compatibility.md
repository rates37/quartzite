# Compatibility

## Versions

|                                             | Required                                           | Tested/Primarily used in Development            |
| ------------------------------------------- | -------------------------------------------------- | ----------------------------------------------- |
| OCaml                                       | 5.1.0 or later                                     | 5.1.1                                           |
| Hardcaml and the other library dependencies | `>= v0.17.0 & < v0.18~`                            | v0.17                                           |
| Quartus Prime                               | a version with device support for the board's FPGA | Lite 18.1.0                                     |
| ModelSim                                    | ModelSim-Intel (for `quartzite simulate`)          | the Starter Edition installed with Quartus 18.1 |

The Hardcaml range is narrow because quartzite uses `Interface.Update` and the ppx attributes, which have changed between Hardcaml releases. Upgrading this library's dependencies is planned but not an immediate priority.

## Operating systems

| Setup                                            | Status     |
| ------------------------------------------------ | ---------- |
| WSL 2 (Ubuntu) with Quartus installed on Windows | tested     |
| Linux with a Linux Quartus install               | tested     |
| Native Windows                                   | not tested |
| WSL 1                                            | not tested |

Under WSL, the Quartus tools are the Windows `.exe` files, run through WSL's interop, and the board is reached through the Windows JTAG server and driver. A project must be under `/mnt/` for Quartus to build it. See [Quartus and WSL](quartus-and-wsl.md).

## What each feature needs

| Feature                                                                      | Needs                                                                                  |
| ---------------------------------------------------------------------------- | -------------------------------------------------------------------------------------- |
| writing a design, generating Verilog, simulating, tests                      | OCaml and the opam packages only                                                       |
| `-emit-project`, without a compile                                           | a Quartus version for the `.qpf`: an install, or manually given via `-quartus-version` |
| compiling: `check`, `compile`, `estimate`, `fit`, `sta`, `assemble`, `sweep` | Quartus, with device support for the board's FPGA family                               |
| `program`, `flash`, `cables`                                                 | the Quartus programmer and `jtagconfig`, Quartus, and the USB-Blaster driver           |
| `Jtag_master`, `Jtag_uart` and `Sdram.Intel` in a design                     | Quartus' Platform Designer (part of Quartus) which generates the IP during the compile |
| `Jtag_master` and `Probe` from the host                                      | `system-console`, part of Quartus (in `quartus/sopc_builder/bin`)                      |
| `quartzite terminal`                                                         | `nios2-terminal`, from the Nios II EDS, installed beside Quartus (`nios2eds/bin`)      |
| `quartzite simulate`                                                         | ModelSim-Intel, a separate component of the Quartus installer                          |
| `quartzite archive`                                                          | Quartus                                                                                |

`quartzite doctor` reports the Quartus install and the Nios II tools it found. A feature whose tool is missing fails with a message naming the missing tool.

## Boards

See [the board list](../boards/README.md). Each board is tested on hardware with the versions above.
