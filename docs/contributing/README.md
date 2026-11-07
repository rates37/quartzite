# Contributing

Who this is for: anyone contributing to quartzite.

## What is wanted/needed:

- Boards: A board with an Intel or Altera FPGA is mostly data: a pin table, a few counts and its peripherals. [Adding a device or a board](porting/README.md) takes a port from nothing to a board that builds, simulates, compiles and programs
- Drivers: A part found on one or more boards, with a simulation model
- Fixes: to the code or the docs, and reports of what does not work on your setup. [Troubleshooting](../user/troubleshooting.md) ends with what to put in a bug report

## What belongs in this project

A feature belongs in quartzite if it is specific to a board, to an Intel or Altera device, or to the Quartus toolchain. A generic circuit belongs in Hardcaml, or in a library of its own.

Examples of things that are in scope:

- a board's pin table, clocks, and peripherals
- a driver for a part on a board, such as an SDRAM chip
- Quartus project generation, reports, and the toolchain
- Intel IP instantiated from OCaml (such as the PLL)
- Avalon, Intel's bus, (no existing package provides it)

Examples of things that are out of scope:

- a FIFO, an arbiter or a UART core: Hardcaml or a standalone library
- a generic bus, such as AXI: `hardcaml_axi`
- Xilinx, Lattice or other vendors' tools
- a CPU written in Hardcaml

`Avalon` names no board and no device, so it could move to its own package later. The `Utilities` helpers are generic too. They stay because designs reach them through `Design.Make` with the board's clock already applied.

## Checklist:

```bash
eval $(opam env)                 # if the switch is not active
dune build                       # must be clean
dune runtest                     # must be clean
dune build @fmt                  # must be clean. Apply updates with --auto-promote
dune build @doc                  # the only check of the markup in doc comments
```

There is currently no CI. Run all four before opening a pull request, be transparent in what you did/didn't get working.

Changes that need Quartus or a board need a run on one. Paste the output into the pull request.

## Pages to Refer To:

|                                                 |                                                                                                                   |
| ----------------------------------------------- | ----------------------------------------------------------------------------------------------------------------- |
| [Architecture](architecture.md)                 | the layers, the dependency rule, and how a board, a driver and a design fit together                              |
| [Conventions](conventions.md)                   | code, errors, naming, `.mli` files, writing style, docs, commit messages, and the checklist before a pull request |
| [Testing the library](testing-the-library.md)   | the test layout, the board suite, golden files, fixtures and hardware tests                                       |
| [Repository layout](repo-layout.md)             | each directory and each module in `src/core`                                                                      |
| [Adding a device or a board](porting/README.md) | a port, end to end                                                                                                |
| [Writing a driver](writing-a-driver.md)         | a driver for a part on a board, its model, and when to use Intel IP                                               |

## Use of AI in Contributions

There is no restriction on the use of generative AI in contributions. The main requirement is that PRs you submit should be correct, functional, and well written. I may ask you to modify your PR before it is accepted. If you have a problem with that, you are welcome to maintain your own fork.
