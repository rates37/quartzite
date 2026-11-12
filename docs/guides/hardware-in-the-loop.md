# Hardware-in-the-loop tests

A test written against `Board_intf.Runtime` can run against the simulator (`Board_sim`) and against a real board (`Board_hardware`) without changes. The real board runs a _HIL build_ of the design, which lets the host set the values on the switches and keys, and read the LEDs and displays over the JTAG cable.

These tests are not part of `dune runtest`. Run before a pull request or a release tag, with a board attached:

```console
$ dune build @hardware
DE10-Lite, simulation: passed
DE2-115, simulation: passed
compiling a HIL build in .../_build/default/test_hardware/build/de10_lite
DE10-Lite, hardware: passed
DE2-115, hardware: skipped, no board attached
```

Both of the board tour examples have passed on their boards. Each attached board runs a full Quartus compile. A board that is not attached is skipped, and with no Quartus install both are skipped and only the simulation runs. Swap boards and run it again to cover the other one.

## A HIL build

`Project.emit ~hil:true`, or an example's `-hil` flag (`make hil`), wraps the design in `Hil.harness`: a `Jtag_master` and a register file between the board and the design.

| Byte address | Register     | Access         | Contents                                           |
| ------------ | ------------ | -------------- | -------------------------------------------------- |
| `0x00`       | `magic`      | read only      | `0x48494c01`                                       |
| `0x04`       | `layout`     | read only      | switch, key, LED and display counts, one byte each |
| `0x08`       | `switches`   | read and write | what the design sees as the switches               |
| `0x0C`       | `keys`       | read and write | what the design sees as the keys, 1 for pressed    |
| `0x10`       | `leds`       | read only      | what the design writes to the LEDs                 |
| `0x14` + 4n  | `display<n>` | read only      | display n as the design drives it. dp in bit 7     |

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

[`test_hardware/shared.ml`](../../test_hardware/shared.ml) holds the shared checks and a suite per board tour.
[`test_hardware/test_board_tour.ml`](../../test_hardware/test_board_tour.ml) runs each suite against `Board_sim`, then builds, compiles and programs a HIL build and runs it against `Board_hardware`.

### Assert on settled state

A simulation runs exact cycles. On hardware the design runs the whole time, `elapse` sleeps, and each register access takes about 3 ms due to JTAG being very slow. Set the inputs, wait long enough for the design to react, and then check the outputs. Never assert on a cycle-exact transition: a test that does will likely pass in simulation and fail inconsistently on the board.

A shared test can use only what `Runtime` has: switches, keys, LEDs and displays. Keep the suites to a few end-to-end checks, otherwise their durations may be very long.

On hardware, `press ?bounce` and `release ?bounce` ignore `bounce`, and every `Runtime` function raises on a JTAG error.

## From OCaml

```ocaml
module Board = Design.Make (Quartzite_de10_lite.De10_lite)

match Board.Hardware.create toolchain () with
| Error _ -> () (* no DE10-Lite attached *)
| Ok board ->
  Board.Hardware.program board ~sof:"build-hil/output_files/board_tour.sof" |> ok_exn;
  Shared.de10_lite_board_tour (module Board.Hardware) board;
  Board.Hardware.close board
```

## Before a release

There is no hardware CI. Before tagging a release, with Quartus installed:

1. `dune build @all` and `dune runtest`.
2. With the DE10-Lite attached, `dune build @hardware`. Check the DE10-Lite line reads
   `hardware: passed`.
3. With the DE2-115 attached, `dune build @hardware` again. Check the DE2-115 line.
