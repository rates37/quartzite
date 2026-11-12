# Installation

## What you need

- opam, with OCaml 5.1 or later
- Quartus Installed (currently primarily tested with Prime Lite 18.1), with device support for your board's FPGA. You can download it from Intel's FPGA Software Download Center
- A supported board: `quartzite boards` and the [boards README](../boards/README.md) lists them

## Install the library:

To use quartzite in your own projects: pin it from GitHub. This installs the library and the `quartzite` command into the current opam switch:

```bash
opam pin add quartzite git+https://github.com/rates37/quartzite
```

To run the examples or do dev work on quartzite, checkout the repo (also see [Contributing](../contributing/README.md):

```bash
git clone https://github.com/rates37/quartzite && cd quartzite
opam install . --deps-only --with-test --with-doc
dune build
dune install  # optional: puts the library and `quartzite` in the switch
```

Without `dune install`, use `dune exec bin/main.exe --` to run the command.

The package asks for OCaml 5.1.0 or later, and quartzite is developed on 5.1.1. If your switch is older, or you want this project's packages kept apart, make a local switch first:

```bash
opam switch create . 5.1.1 --deps-only --with-test --with-doc
eval $(opam env)
```

The Hardcaml range is narrow (`>= v0.17.0 & < v0.18~`). quartzite uses `Interface.Update` and the ppx attributes, and both have changed between Hardcaml releases.

To check the install without Quartus or a board:

```bash
dune runtest
make -C examples/de10_lite/board_tour verilog
```

## Install Quartus

opam does not install Quartus. Get Quartus Prime Lite 18.1 from Intel/Altera and in the installer, ensure you tick the device support for each board you have: MAX 10 for the DE10-Lite, Cyclone IV for the DE2-115, etc. A board page typically names its FPGA family. Also ensure you keep the driver installation ticked at the end.

quartzite finds the install without configuration if it is in one of these places, taking the highest version found:

```
on PATH
/opt/{intelFPGA_lite,intelFPGA,altera}/<version>/quartus
$HOME/{intelFPGA_lite,intelFPGA,altera}/<version>/quartus
/mnt/c/{intelFPGA_lite,intelFPGA,altera}/<version>/quartus  # WSL
/mnt/d/{intelFPGA_lite,intelFPGA,altera}/<version>/quartus  # WSL
```

If installed anywhere else, set the `QUARTUS_ROOTDIR` environment variable, or pass the `-quartus-root DIR` command line option. If either is provided, the default locations above are not searched. [Quartus and WSL](../reference/quartus-and-wsl.md) has details.

## Which operating system

| Setup                                    | Status             |
| ---------------------------------------- | ------------------ |
| WSL 2, with Quartus installed on Windows | tested, functional |
| Linux, with a Linux Quartus              | tested, functional |
| Native Windows                           | not tested         |
| WSL 1                                    | not tested         |

With a Windows Quartus under WSL, two rules apply:

- Keep projects under `/mnt/`: Windows programs typically (and Quartus especially) cannot open a path such as `/home/you/project`, so Quartus cannot build there. quartzite will refuse this before Quartus starts.
- The board is reached through Windows: `jtagconfig` and `quartus_pgm` use the Windows JTAG server and the Windows driver. You don't need any Linux driver.

## Check it

```bash
quartzite doctor
```

On a setup with a DE10-Lite plugged in, it prints something like the following:

```
host         WSL 2 (Ubuntu), kernel 6.18.54.1-microsoft-standard-WSL2
quartus      /mnt/c/intelFPGA_lite/18.1/quartus (version 18.1.0)
             a Windows install, run from WSL through interop
build dir    /mnt/c/Users/you/work: Quartus can build here
nios ii      /mnt/c/intelFPGA_lite/18.1/nios2eds/bin
cables       1) USB-Blaster [USB-0], device 1: 10M50DA(.|ES)/10M50DC, on a DE10-Lite (-board de10_lite)
```

It exits 0 when every line is fine. `build dir` is the current directory, or the one given with the `-dir DIR` command line option.

If a line differs:

| Message                                             | Fix                                                                                                             |
| --------------------------------------------------- | --------------------------------------------------------------------------------------------------------------- |
| `quartus not found`, then a list of places searched | Set `QUARTUS_ROOTDIR` to the install, e.g. `/mnt/c/intelFPGA_lite/18.1`, or pass `-quartus-root`                |
| `build dir ...: Quartus cannot build here`          | Move the project under `/mnt/c/...` (see WSL rules above)                                                       |
| `cables none attached`                              | Plug the board in with the cable on its USB-Blaster port, power it on, check the driver is installed            |
| `cables jtagconfig failed`                          | The JTAG server or the driver is not running. Run `jtagconfig` on its own to see the error and resolve yourself |
| `no board in quartzite's list`                      | The cable reached an FPGA that none of the supported board use                                                  |

With a board plugged in, `quartzite cables` lists each cable and the devices on its JTAG chain:

```
1) USB-Blaster [USB-0]: 1. 10M50DA(.|ES)/10M50DC (0x031050DD)
```

It prints `no cables attached` if there are none.
