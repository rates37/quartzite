# Testing the library

A change will definitely not be accepted without sufficient tests (and them all passing). `dune runtest` runs everything except the hardware tests, and doesn't need Quartus or a board.

## The layout:

| Where                                            | Description                                                                     |
| ------------------------------------------------ | ------------------------------------------------------------------------------- |
| `test/`                                          | one dune library with `(inline_tests)`: the library's tests                     |
| `test/board_tests.ml`                            | the checks every board must pass, as a functor                                  |
| `test/test_de10_lite.ml`, `test/test_de2_115.ml` | checks and output specific to one board                                         |
| `test/golden/`                                   | the generated `.qsf`, `.sdc`, `.qpf` and Verilog for each board                 |
| `test/reference/`                                | committed Quartus output and vendor files that the tests read                   |
| `examples/*/*/test/`                             | each example's own tests, through `Board.Sim`                                   |
| `test/examples/`                                 | examples from `examples/common/` built for each board, for tests that run both  |
| `test_hardware/`                                 | hardware-in-the-loop tests, run by `dune build @hardware` with a board attached |

`(modules :standard \ gen_golden)` picks up every module, so adding `test/test_foo.ml` is all a new test file needs. There is no special test runner and they do not need to be registered anywhere else.

## The board suite

Checks that must hold for any board live in one place, [test/board_tests.ml](../../test/board_tests.ml), as a functor applied once per board:

```ocaml
module _ = Make (Quartzite_de10_lite.De10_lite)
module _ = Make (Quartzite_de2_115.De2_115)
```

Adding a board to the suite is just adding one of those lines. It covers button polarity, display polarity and the decimal point (if the board has one), the power-on reset, wrong-width and wrong-display-count errors, every pin having an explicit `IO_STANDARD`, Verilog ports matching `.qsf` targets, duplicate pin locations, every register in the top level being clocked by one of the board's oscillator ports (Hardcaml's `Design_rule_checks.verify_clock_pins`), and the pin table against the vendor reference.

### Shared checks print nothing when they pass

`ppx_expect` ties an expectation to its place in the source, so a suite inside a functor shares one expect block across every board. Two boards printing different output fail with "Test ran multiple times with different test outputs". Board-specific output goes in [test/test_de10_lite.ml](../../test/test_de10_lite.ml) and [test/test_de2_115.ml](../../test/test_de2_115.ml).

### Checks are functions and tests wrap them

Each check takes `(module B : Board_intf.S)`, so a negative control can hand it a deliberately broken board and assert on the complaint. Follow this pattern for anything new.

## What a good test does:

It fails when the feature is removed. A check that has never been seen to fail might never actually fail, even when it should. Every new check should get a negative control: a test that feeds it a broken input and shows the complaint.

It does not assert against the thing it tests. The reset test does not check "the reset is exactly 256 cycles" by reading the constant the RTL reads, since that moves with any change and catches nothing. It checks the design is held at power-on, that `release_reset` is enough, and that reset never comes back.

It is deterministic. No timestamps, no absolute paths, no output that depends on a specific environment property. This is why `Constraints.qpf` leaves out the `DATE` line Quartus writes.

It is read EXTREMELY CAREFULLY before it is promoted. For an expect test or a golden file, the diff is the review. Only run `dune promote` only after reading what changed.

It simulates fewer than about a million cycles. Shrink the instance, not the check: `sram_test` takes `~words`, and its test runs two passes over 4096 words, not one over all 1,048,576. A test that cannot be made that short does not belong in `dune runtest`.

## Fixtures

Tests that need Quartus output read committed files in `test/reference/`: trimmed `.rpt` and `.qmsg` files from real compiles, `.pin` files, and Intel's reference `.qsf` for each board, which the pin tables are checked against. To add one, run the compile, trim the file to what the test reads, and commit it.

Anything that needs a real Quartus install or a board must skip cleanly when it is absent. Refer to `test/test_toolchain.ml` for an example.

## Hardware tests

A test written against `Board_intf.Runtime` can run against the simulator (`Board_sim`) and a real board running a HIL build (`Board_hardware`). The tests in `test_hardware/` run only with `dune build @hardware`, which builds, programs and drives the attached board. They are not part of `dune runtest`.
