# Adding a device or a board

This guide goes through the process of adding support for a development board or an FPGA part quartzite does not support to one that builds, simulates, compiles, programs and flashes, etc. in simulation and on the real board. It is written based on some internal notes from when the DE2-115 support was added.

It covers two jobs that often come together:

- A device: the FPGA part, and the family it belongs to if quartzite doesn't support that family yet. Lives under `src/devices/<family>/`.
- A board: the pins, clocks, counts and peripherals of one development board, on a device that exists. Lives under `src/boards/<board>/`.

## Which port is yours

Look up the board's FPGA part number in its user manual, then find its family in [the board list](../../boards/README.md) or under `src/devices/`. Using that, follow the flow chart below:

```mermaid
flowchart TD
  start["the board's FPGA part number"] --> family{"Is its family supported?<br/>(e.g., MAX 10, Cyclone IV E)"}
  family -->|no| device["write the family's device library<br/>src/devices/&lt;family&gt;/"]
  device --> newpart["add the part"]
  family -->|yes| part{"Is the part supported?"}
  part -->|no| newpart
  part -->|yes| board["write the board library<br/>src/boards/&lt;board&gt;/"]
  newpart --> board
```

A board with a part quartzite already has support for can skip [the device library](the-device.md). A new part in a known family only needs the [`Part`: what varies between parts](the-device.md#part-what-varies-between-parts) and [A device module for one part](the-device.md#a-device-module-for-one-part).

Before you start, read [When the board does not fit the abstraction](before-you-start.md#if-the-board-does-not-fit-the-abstraction). A board that does not fit the shared interfaces necessitates a change to core (which should be done with care).

## The steps

| #   | Step                                                                                                       | Page                                    |
| --- | ---------------------------------------------------------------------------------------------------------- | --------------------------------------- |
| 1   | Check you have what you need, whether the board fits, and gather its properties (BRAM count, IDCODE, etc.) | [Before you start](before-you-start.md) |
| 2   | The device library: the family, the part, the PLL, attributes and bank map                                 | [The device library](the-device.md)     |
| 3   | The board library: the pin table, clocks and board module, and the command line's list of boards           | [The board library](the-board.md)       |
| 4   | The peripherals: each part beyond the basic switches, keys, LEDs and displays                              | [Peripherals](peripherals.md)           |
| 5   | The tests: the board suite, goldens and the board's own tests                                              | [Tests](tests.md)                       |
| 6   | Add some example design(s)                                                                                 | [An example design](an-example.md)      |
| 7   | Compile, program, flash and test on the board, host access and the hardware tests                          | [On the hardware](on-hardware.md)       |
| 8   | The board page, the changelog, etc.                                                                        | [Document it](documenting-it.md)        |

## The shape of the result

For a board `myboard` on a part `XYZ` in a family `myfamily`, the files are:

```
src/devices/myfamily/              library quartzite.myfamily   (new family only)
  dune
  part.ml / part.mli               what varies between parts of the family
  pll.ml                           the family's PLL
  attribute.ml                     synthesis attributes
  device.ml                        Device.Make (P) : Device_intf.S
  device_xyz.ml                    one part, one package
  banks_xyz<package>.ml / .mli     generated: which I/O bank each pin is in

src/boards/myboard/                library quartzite.myboard
  dune
  pins.ml / pins.mli               the pin table
  clocks.ml / clocks.mli           the clock inputs, named
  peripherals.ml / .mli            everything beyond switches, keys, LEDs, displays
  myboard.ml / myboard.mli         Basic, and Board.Make (Basic)

test/
  test_myboard.ml                  board-specific expect tests
  reference/myboard.qsf            the vendor pin assignments, trimmed
  golden/myboard.{qsf,sdc,qpf,v}   generated constraint files and top level, committed
  board_tests.ml                   one line: module _ = Make (...)
  gen_golden.ml, dune              the golden rules for the board
  test_cli.ml                      the board in [boards] and the IDCODE lookup

bin/boards/quartzite_boards.ml     the board in the list the command line and examples share
bin/boards/dune                    the board's library
examples/myboard/                  only for an example that uses a part of this board alone

test/examples/board_tour_myboard/  the board tour built for the board, for the tests below

test_hardware/shared.ml            the board tour's suite, run on both backends
test_hardware/test_board_tour.ml   the board, in the @hardware runner
test_hardware/dune                 the board's libraries
test/test_shared_board_tour.ml     the same suite, in simulation, in dune runtest
```

Nothing under `src/core/` should change. If you find you need to change it, read [When the board does not fit the abstraction](before-you-start.md#if-the-board-does-not-fit-the-abstraction) first. If you still think a change is necessary be sure to explain it clearly in your PR.

The dependency rule sets which library can refer to which:

```
board  ->  driver  ->  device  ->  core  ->  Hardcaml
```

A device library depends on `quartzite` only. A board library depends on `quartzite` and its device library.

## Checklist

Device (if added a new family or part):

- [ ] `Family` constructor exists and its `to_string` matches Quartus' spelling
- [ ] `src/devices/<family>/dune`
- [ ] `Part.t` with name, `block_ram_blocks`, the capacity numbers and `jtag_idcode`, each with its source in the `.mli`
- [ ] `Device.capacity` checked against a fit report with `Report.assert_capacity_matches`
- [ ] `pll.ml`: `Pll.Make` for an `altpll` family, or a new implementation of `Pll_intf.S`
- [ ] `attribute.ml`: `Attribute.Make` with the family's block RAM
- [ ] `device.ml`: every `Device_intf.S` field, with the optional features right
- [ ] `device_<part>.ml` per part and package
- [ ] bank map generated, and count is equal to the fit report's pin denominator, with an `.mli`

Board:

- [ ] `src/boards/<board>/dune`
- [ ] `pins.ml` / `.mli`: generated with `quartzite import-qsf`, regrouped, one documented `val` per group, and `quartzite pins -check` clean against the vendor file
- [ ] `clocks.ml` / `.mli`: every clock input
- [ ] `peripherals.ml` / `.mli`: `Peripheral.None` or all the peripherals present on the board
- [ ] `<board>.ml`: `Basic` complete, `Board.Make`, aliases re-exported
- [ ] `<board>.mli`: written out, module aliases, documented
- [ ] `bin/boards/quartzite_boards.ml` entry and `bin/boards/dune` library exist

Tests:

- [ ] `test/dune` libraries
- [ ] `module _ = Make (...)` in `test/board_tests.ml`
- [ ] `test/reference/<board>.qsf`
- [ ] goldens: `gen_golden.ml`, six rules, `test/golden/<board>.*` reviewed and promoted
- [ ] `test/test_<board>.ml`: identity assertions, facts, peripherals, negative controls
- [ ] `test/test_cli.ml`: summary and IDCODE
- [ ] `test/examples/board_tour_<board>`, a copy of the dune file of another board's, with the board id changed
- [ ] the board tour's suite in `test_hardware/shared.ml`
- [ ] the suite in simulation in `test/test_shared_board_tour.ml`
- [ ] the board in `test_hardware/test_board_tour.ml` and `test_hardware/dune`
- [ ] `dune build`, `dune runtest`, `dune build @fmt`, `dune build @doc` are all clean (and you check properly!)

Hardware:

- [ ] the examples in `examples/common/` compile with `BOARD=<board>`, and any warning they raise on this board alone is researched and allowed in the board's `message_policy`
- [ ] `quartzite doctor` names the board
- [ ] every switch, key, LED, digit, clock and peripheral tested and functional on a real board
- [ ] flashed and booted after a power cycle (if board/chip supports it)
- [ ] PLL factors match, ROM contents read back, block RAM denominator matches
- [ ] `init -board <board>` builds, tests, compiles, and programs
- [ ] `jtag_registers`, `probe_counter` and `jtag_console` passing with `BOARD=<board>` (see [Host access over JTAG](on-hardware.md#host-access-over-jtag))
- [ ] `dune build @hardware` passes for the board with it attached, output is included in the pull request ([Hardware-in-the-loop tests](on-hardware.md#hardware-in-the-loop-tests))
- [ ] `make hil` in the board tour (or other example(s)) builds and programs successfully

Documentation:

- [ ] README and `docs/` updated, a board page, a `CHANGELOG.md` entry
- [ ] Anything unverified is clearly and honestly listed in the PR description
