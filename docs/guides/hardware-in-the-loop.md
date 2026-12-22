# Hardware-in-the-loop tests

A test written against `Board_intf.Runtime` can run against the simulator (`Board_sim`) and against a real board (`Board_hardware`) without changes. The real board runs a _HIL build_ of the design, which lets the host set the values on the switches and keys, and read the LEDs and displays over the JTAG cable.

```mermaid
flowchart LR
  test["a shared test<br/>(module R : Board_intf.Runtime)"]
  test -->|Board.Sim| sim["Cyclesim, running the<br/>generated top level"]
  test -->|Board.Hardware| master["Jtag_master.connect<br/>(system-console)"]
  master --> usb["USB-Blaster"]
  subgraph board["the board, programmed with a HIL build"]
    harness["Hil.harness<br/>Jtag_master and a register file"] --> design["the design"]
  end
  usb --> harness
```

`Board.Sim` is `Board_sim` and `Board.Hardware` is `Board_hardware`, each made for the board by `Design.Make`. Both implement `Board_intf.Runtime`, so the test takes either one as its first argument.

These tests are not part of `dune runtest`. Run before a pull request or a release tag, with a board attached:

```console
$ dune build @hardware
DE10-Lite, simulation: passed
DE2-115, simulation: passed
DE10-Lite: compiling a HIL build in .../test_hardware/build/de10_lite, from Synthesis
DE10-Lite: programmed
DE10-Lite, hardware: passed
DE2-115, hardware: skipped, no board attached
```

Run again with no change, it neither compiles or programs:

```console
$ dune build @hardware
DE10-Lite, simulation: passed
DE2-115, simulation: passed
DE10-Lite: compile skipped, every stage is current
DE10-Lite: programming skipped, the board already runs this build
DE10-Lite, hardware: passed
DE2-115, hardware: skipped, no board attached
```

Each board's project is in `test_hardware/build/<board>` in the source tree, where it is kept between runs. An attached board only compiles the Quartus stages whose inputs changed (see [Skipping what has not changed](../reference/command-line.md#skipping-what-has-not-changed)), and is only programmed when it is not already running the build (see [A HIL build](#a-hil-build)). A board that is not attached is skipped. With no Quartus install, both are skipped and only the simulation runs. Swap boards and run it again to cover the other one.

## A HIL build

`Project.emit ~hil:true`, or an example's `-hil` flag (`make hil`), wraps the design in `Hil.harness`: a `Jtag_master` and a register file between the board and the design.

| Byte address | Register     | Access         | Contents                                           |
| ------------ | ------------ | -------------- | -------------------------------------------------- |
| `0x00`       | `magic`      | read only      | `0x48494c03`                                       |
| `0x04`       | `layout`     | read only      | switch, key, LED and display counts, one byte each |
| `0x08`       | `identity`   | read only      | 32 bits of a hash of the project's files           |
| `0x0C`       | `switches`   | read and write | what the design sees as the switches               |
| `0x10`       | `keys`       | read and write | what the design sees as the keys, 1 for pressed    |
| `0x14`       | `reset`      | read and write | 1 holds the design's clear high                    |
| `0x18`       | `leds`       | read only      | what the design writes to the LEDs                 |
| `0x1C` + 4n  | `display<n>` | read only      | display n as the design drives it. dp in bit 7     |

The last byte of `magic` is the register map's version. `Board_hardware.program` refuses a HIL build with a different one, so rebuild a HIL bitstream made before the map changed.

`identity` identifies one build from another. `Project.emit_hil` emits the project with the identity at 0, hashes the files, and emits it again with the hash, which it returns. The same design, board and Quartus version give the same value. Given it, `Board_hardware.program ~identity` reads the register first, and does not program a board that already runs that build. It returns `` `Already_running `` then, and `` `Programmed `` otherwise.

Note: In a HIL build the physical switches and keys do nothing. The design reads the registers, which the host writes, and flipping a switch has no effect. The LEDs and displays still show what the design drives, so you can watch a test run, but the inputs don't do anything, since they are driven by the host PC over the JTAG link.

`make hil` builds into `build-hil/`, beside the production `build/`. The two are different bitstreams.

## Writing a shared test

```ocaml
let switches_mirror (type a) (module R : Board_intf.Runtime with type t = a) (t : a) ~pattern =
  R.set_switches t pattern;
  R.elapse t settle;
  expect ~what:"leds" ~actual:(leds_as_int (R.leds t)) ~expected:pattern
;;
```

[`test_hardware/shared.ml`](../../test_hardware/shared.ml) holds the shared checks and the board tour's suite, `board_tour`, which takes the board's switch and display counts.
[`test_hardware/test_board_tour.ml`](../../test_hardware/test_board_tour.ml) runs the suite on each board, against `Board_sim`, then builds, compiles and programs a HIL build and runs it against `Board_hardware`.

### Assert on settled state

A simulation runs exact cycles. On hardware the design runs the whole time, `elapse` sleeps, and each register access takes about 3 ms due to JTAG being very slow. Set the inputs, wait long enough for the design to react, and then check the outputs. Never assert on a cycle-exact transition: a test that does will likely pass in simulation and fail inconsistently on the board.

`leds` and `displays` share a single register access. The first of them after an input change or an `elapse` reads the LED and display registers together. Later calls return those values until the next input change or `elapse`. To see the design move on, call `elapse` between observations.

A shared test can use only what `Runtime` has: switches, keys, LEDs, displays, and `reset`. Keep the suites to a few end-to-end checks, otherwise their durations may be very long.

### Resetting between checks

`R.reset t` holds the design's clear high and releases it, so a check can start from the design's cleared state without reprogramming the board. The switch and key settings are kept. Nothing outside the design is reset: an SDRAM keeps its contents, and a register without a clear keeps its value. In a HIL build the `reset` register drives the clear, and the harness's own registers stay out of it, so the JTAG connection stays up. `Board_sim` holds the clear for the power-on reset's 256 cycles, and returns at the same point `release_reset` does. On the board the clear is held for the two register writes, about 6 ms.

The input `Board_sim` uses for this is not a board port, so a ModelSim testbench generated from the run with `Vendor_sim` does not repeat the reset.

On hardware, `press ?bounce` and `release ?bounce` ignore `bounce`, and every `Runtime` function raises on a JTAG error.

## From OCaml

```ocaml
module Board = Design.Make (Quartzite_de10_lite.De10_lite)

match Board.Hardware.create toolchain () with
| Error _ -> () (* no DE10-Lite attached *)
| Ok board ->
  let (_ : [ `Programmed | `Already_running ]) =
    Board.Hardware.program board ~sof:"build-hil/output_files/board_tour.sof" |> ok_exn
  in
  Shared.board_tour
    (module Board.Hardware)
    board
    ~num_switches:Board.num_switches
    ~num_seven_segment:Board.num_seven_segment;
  Board.Hardware.close board
```

## Before a release

There is no hardware CI. Before tagging a release, with Quartus installed:

1. Set `(version ...)` in `dune-project` to the new version, and run `dune build` to
   update `quartzite.opam`. The tag does not set the version: `quartzite version` prints
   the one in `dune-project`.
2. `dune build @all` and `dune runtest`.
3. With the DE10-Lite attached, `dune build @hardware`. Check the DE10-Lite line reads
   `hardware: passed`.
4. With the DE2-115 attached, `dune build @hardware` again. Check the DE2-115 line.
