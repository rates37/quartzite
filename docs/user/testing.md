# Testing a design

## The board simulator

`Design.Make` gives every design a `Sim`, which is a simulator of the whole board. It runs the generated top level. A test can sets switches, presses keys, read LEDs and displays, peripherals, etc.

```ocaml
let%expect_test "with SW0 down the LEDs mirror the switches" =
  let sim = Sim.create_simple ~clock:spec (create ~spec) in
  Sim.release_reset sim;
  Sim.set_switches sim 0b0110100110;
  Sim.cycles sim 1;
  print_string (Sim.to_string sim);
  [%expect
    {|
    SW    ▼▲▲▼▲▼▼▲▲▼      LEDR  ○●●○●○○●●○
    KEY   [ ] [ ]         HEX   [A][6][ ][ ][0][0]
    |}]
;;
```

The snippet above is a test from the board tour example. `Sim.to_string` draws a text representation of the board: switches up (▲) or down (▼), LEDs on (●) or off (○), keys pressed (`[*]`) or not (`[ ]`), and the character shown on each display.

The calls a test uses:

| Call                                                       | Description                                                          |
| ---------------------------------------------------------- | -------------------------------------------------------------------- |
| `Sim.create_simple ~clock create`                          | builds the simulator. `Sim.create` takes a `create` with a `Scope.t` |
| `Sim.release_reset sim`                                    | runs the power-on reset sequence                                     |
| `Sim.reset sim`                                            | resets the design again, keeping the switch and key settings         |
| `Sim.set_switches sim 0b0101`, `Sim.set_switch sim 3 true` | sets switches, switch 0 in bit 0                                     |
| `Sim.press sim 0`, `Sim.release sim 0`                     | presses / releases a key. `~bounce` adds a mechanical contact bounce |
| `Sim.cycles sim n`                                         | run `n` clock cycles                                                 |
| `Sim.elapse sim span`                                      | runs for a span of time, in cycles of the simulation's clock         |
| `Sim.leds sim`                                             | the LEDs as a `bool array`, `true` == on                             |
| `Sim.displays sim`                                         | the displays as a `char option array`, display 0 first               |

Everything is in positive logic. `press` means the key is down, whatever voltage/logic level the board's pin goes to. `displays` returns characters, decoded from the segments with `Seven_segment.to_char` so a test can print "display 0 reads `4`" and not a segment bit pattern.

Some things to note:

- Reset is not run for you: `create` leaves the power-on reset asserted, so a test can observe what happens during it. Typically you will call `release_reset` first unless that is the point.
- Simulate a slower clock: A second at 50 MHz is 50 million cycles, which is inefficient to simulate all of. Build the design with `?spec` and give the simulator the same clock, like the `init` template does:

  ```ocaml
  let spec = { primary_clock with frequency_hz = 100 }
  let sim = Sim.create_simple ~clock:spec (create ~spec)
  (* Now Sim.elapse sim (Time_ns.Span.of_sec 1.0) is 100 cycles instead of 50 million*)
  ```

  The design takes the clock as a parameter for this to work. Counter widths and timing helpers such as a debounce window are worked out when the design is built, so slowing the simulator alone changes nothing. `primary_domain ?spec i` does that, and without `?spec` it uses the board's real clock frequency.

- Long runs are slow: the simulator is Hardcaml's Cyclesim, which evaluates every cycle in OCaml. Keep a test to the cycles it needs, with a slower clock as above.

## Expect tests and reading a diff

The tests use `ppx_expect`. An `[%expect]` block holds what the test printed the last time it passed. `dune runtest` runs every test and prints nothing when they all match. If there is a mismatch, it prints a diff of the test file:

```
File "test/test_hello.ml", line 1, characters 0-0:
...
   [%expect
     {|
     after 5.5 s: 05
-    reversed for 3 s: 02
+    reversed for 3 s: 08
     |}]
```

If the new output is right/expected, because you meant to change the behaviour, `dune promote` writes it into the file. If not, the design has a bug. Either way always read the diff carefully before promoting.

Print what a person would check on the board, such as the characters on the displays, the LEDs, or a count. A test that prints the board, as `to_string` does, shows its intent in the expectation.

## Attaching a part model

A part on a board that is outside the FPGA (e.g., wired to a peripheral's pins), is simulated by a model attached with `Sim.attach`. A model is a function of the peripheral output and input records, called once per cycle before the clock edge. This one below echoes a design's `tx` output into its `rx` input:

```ocaml
Sim.attach sim (fun outputs inputs -> inputs.rx := !(outputs.tx))
```

Models are attached in order, and each reads the outputs from the previous edge. The drivers come with models of the parts they drive:

### GPIO header

`Gpio.Sim` is whatever is on the other side of the header (jumpers between pins and pins driven from outside). Since GPIO pins can be inputs or outputs, it raises if two drivers disagree about direction.

```ocaml
let header = Gpio.Sim.create () in
Gpio.Sim.jumper header (Gpio.Pin.of_index 0) (Gpio.Pin.of_index 1);
Sim.attach sim (fun o i -> Gpio.Sim.model header o.gpio i.gpio)
```

A pin that isn't driven reads `false`, or `true` with `Gpio.Sim.create ~undriven:true ()`. The model has no weak pull-up, so a design that uses `Gpio.weak_pull_up` is tested with `~undriven:true`. See [GPIO and headers](../guides/gpio-and-headers.md).

### VGA monitor

`Vga.Sim.monitor` finds each frame from the sync pulses, as a monitor does, checks the timing against the video mode, and keeps the visible pixels:

```ocaml
let monitor = Vga.Sim.monitor Quartzite_drivers.Vga.Timing.vga_640x480_60 in
Sim.attach sim (fun o _ -> Vga.Sim.model monitor o.vga);
Sim.release_reset sim;
while Vga.Sim.num_frames monitor = 0 do
  Sim.cycles sim 1000
done;
Vga.Sim.write_ppm monitor ~dir:"frames"
```

`write_ppm` writes `frame_0000.ppm` and on, which most image viewers will open. One 640x480 frame is about 420,000 cycles, about ten seconds of simulation. Inline tests run in a directory dune deletes, so write frames from an executable run by a dune rule, like the `vga_bars` examples do. See [VGA](../guides/vga.md).

### Memory and other chips

The SDRAM, SRAM and accelerometer drivers each have a chip model that answers the design's pins as the part would. The memory models also check the chip's timing rules and fail the test when the design breaks one. See [SDRAM](../guides/sdram.md), [SRAM](../guides/sram.md) and [the accelerometer](../guides/accelerometer.md).

## Waveforms

`Sim.create ~waves:true` records a waveform. `Sim.waveform` gives it back for `Hardcaml_waveterm` to print in a terminal, and `Sim.save_vcd` writes it to a file:

```ocaml
let sim = Sim.create ~waves:true design in
Sim.release_reset sim;
Sim.set_switches sim 0b0101010101;
Sim.cycles sim 100;
Sim.save_vcd sim ~file:"run.vcd"
```

GTKWave, Surfer, and ModelSim (among other programs) can all open the result. ModelSim reads one directly, or converts it: `vcd2wlf run.vcd run.wlf`.

One cycle is one period of the clock `create` was given (in picoseconds), so a cursor reads in the same units a scope trace does. The board's clock ports are replaced by a single clock of that period, because Cyclesim clocks the design and not the port, so its record of a clock port never actually toggles.

`save_vcd` raises unless `~waves:true` was passed, since nothing would get recorded.

## Checks that need no Quartus

Some mistakes fail when the design is elaborated, which happens in `Sim.create` and when `main` writes the Verilog. A test that creates the simulator can therefore find them in `dune runtest` before running a Quartus compile:

- A combinational loop, a path from a signal back to itself through no register, fails with `"Combinational loop"` and the signals in the loop.
- A `wire` that is never assigned with `<==` fails with `"circuit input signal must have a port name (unassigned wire?)"` and the wire.

`utilization` gives Hardcaml's estimate of what a design uses, (without/before Quartus' synthesis). It takes a `create` with a scope, as `Sim.create` does:

```ocaml
print_s [%sexp (utilization (fun _scope i -> create i) : Circuit_utilization.t)]
```

For the design `quartzite init` writes, the estimate includes:

```
 (adders ((count 3) (total_bits 42) (max_instance_bits 26)))
 ...
 (registers ((count 3) (total_bits 42)))
```

It counts logic, adders, comparators, multiplexers and registers, in bits. The 42 register bits match the 42 registers in Quartus' report for the same design. A vendor primitive (a PLL, a block RAM from `Memory`, or JTAG IP) is listed by name under `instantiations` and not sized, so for those the fit report has the real numbers. [Building and programming](building-and-programming.md#reading-the-result) shows that report.

## Simulator Limitations / Misc Notes:

Cyclesim has no model of a vendor primitive. A PLL simulates as its reference clock, so a design that divides a clock by two simulates as though it did not, and a ROM simulates as a multiplexer. When that matters, run the same test in ModelSim with Intel's models: [Simulation in ModelSim](../guides/simulation-in-modelsim.md).

`Sim.Physical` reads and drives the raw pins, for testing the top level itself. A peripheral's pins are there too, typed by the board: on the DE2-115, `!((Sim.Physical.peripheral_outputs sim).green_leds.leds)` reads the green LEDs.

To run the same test on a real board as well, write it against `Board_intf.Runtime`: [Hardware-in-the-loop tests](../guides/hardware-in-the-loop.md).
