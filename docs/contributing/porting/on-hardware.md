# On the hardware

## Checking it against Quartus and the board

`dune runtest` proves the OCaml is consistent with itself and with the vendor's pin table. It does not prove Quartus accepts the family string, fits the pins in their banks, builds the PLL you asked for, or that the board can successfully be programmed with the image.

### Build the Quartus project

```bash
make -C examples/myboard/board_tour compile
```

`compile` emits the project into `examples/myboard/board_tour/build/` (gitignored), runs the full flow, prints the report, and applies the allowlist.

### Compile and read the warnings

A compile that finishes but emits an unlisted warning ends like this:

```
("Quartus produced warnings that are not in the allowlist"
 (((severity Warning) (code 15714)
   (symbol WCUT_CUT_ATOM_PINS_WITH_INCOMPLETE_IO_ASSIGNMENTS) (tool Fitter)
   (text "Some pins have incomplete I/O assignments. Refer to the I/O Assignment Warnings report for details"))
  ...)
 (codes (15714 169177)))
```

Look each one up before allowing it. Most point at a report panel:

```bash
grep -n "I/O Assignment Warnings" -A12 examples/myboard/board_tour/build/output_files/board_tour.fit.rpt
```

```
; ledr[0]  ; Missing drive strength and slew rate ;
```

Common codes seen so far and what they meant:

| Code         | Meaning                                                                                                                        |
| ------------ | ------------------------------------------------------------------------------------------------------------------------------ |
| 13024, 13410 | outputs stuck at a constant: segments or LEDs the design does not drive                                                        |
| 15610, 21074 | inputs driving no logic. Only an input read through logic Quartus removes, since an unread input has no port                   |
| 15714        | incomplete I/O assignments: every output's drive strength, and its slew rate on Cyclone IV E. In each board's `message_policy` |
| 169177       | AN 447: pins at 3.3 V. Every 3.3 V input on MAX 10, the three clock inputs on the DE2-115. In each board's `message_policy`    |
| 292013       | LogicLock needs a licence (Quartus Lite). In `Message_policy.always_allowed`                                                   |
| 10036        | a constant Hardcaml emits and nothing reads                                                                                    |

A critical warning or error is never allowed. An error 169026 or 169027 means a bank holds two voltages. `Io_bank.check` should have caught it at link time, so if the fitter finds one, the bank map or `vccio_volts` is wrong.

When the codes are understood and you decide to allow them, add the design's own to `main.ml` and any the whole board emits to the board, then confirm against the finished compile without compiling again. The `report` command takes the full list, since it goes straight to `Report` and adds nothing:

```bash
dune exec bin/main.exe -- report -dir examples/myboard/board_tour/build/output_files \
  -project board_tour -allow 13024,13410,15714,169177,292013
```

### Read the report

```
compiled
resources
  logic elements 274 / 114,480 (< 1%)
  registers      126
  memory bits    0 / 3,981,312 (0%)
  multipliers    0 / 532 (0%)
  pins           108 / 529 (20%)
  plls           0 / 4 (0%)
timing
  clk50      fmax 144.84 MHz (restricted 144.84), worst setup 13.096 ns, worst hold 0.181 ns
  clk50_2    fmax 195.43 MHz (restricted 195.43), worst setup 14.883 ns, worst hold 0.182 ns
  clk50_3    fmax 195.39 MHz (restricted 195.39), worst setup 14.882 ns, worst hold 0.181 ns
```

Check the following:

- `pins` equals the length of `Pins.all`, out of the package's signal pin count
- Every denominator matches the part's `Device.capacity`. Assert it, the way `test_report.ml` does for the 10M50 and the EP4CE115:
  ```ocaml
  Report.assert_capacity_matches report Device_<part>.capacity
  ```
  This settles the numbers taken from the overview table, and it is worth keeping a trimmed copy of the Fitter Summary under `test/reference/` so the check runs without a compile afterwards
- Every clock input that drives logic appears under `timing`, with a plausible Fmax
- Resources parse at all. `Report` reads "Total logic elements", "Logic utilization (in ALMs)" or "Total combinational functions" for logic, "Total memory bits" or "Total block memory bits" for memory, and "Embedded Multiplier 9-bit elements" or "Total DSP Blocks" for multipliers. A new family whose fit summary names these differently shows as 0. Add the name to the lookup list in `Report.parse_resources`.
- That the family string was accepted.

`output_files/<project>.pin` also has the pins as Quartus placed them, which `Report.pin_assignments_of_string` parses. [Pins Quartus placed](../../reference/checking-a-compile.md#pins-quartus-placed) describes checking them against the board. Worth doing on a first compile.

### Program, look, flash, power-cycle

```bash
dune exec bin/main.exe -- cables
dune exec bin/main.exe -- doctor
make -C examples/myboard/board_tour program
```

`doctor` should end with your board's name:

```
cables       1) USB-Blaster [USB-0], device 1: 10CL120(Y|Z)/EP3C120/.., on a DE2-115 (-board de2_115)
```

If it says "no board in quartzite's list", `jtag_idcode` does not match what jtagconfig printed. Programming goes through the same match, so a wrong `jtag_idcode` fails `program` with "No device on the JTAG chain has the board's IDCODE" and the code it did find.

`quartus_pgm` sometimes fails with "Can't scan JTAG chain. Error code 87", especially right after a power cycle. Run `jtagconfig` and try again.

Then watch the board, and go through every behaviour from [What the design should exercise](an-example.md#what-the-design-should-exercise) one at a time: each switch, each key, each LED, each digit, each clock's blinker, each peripheral, and so on. A wrong result points at a specific field, e.g.:

| Symptom                                                    | Likely cause                                                                                |
| ---------------------------------------------------------- | ------------------------------------------------------------------------------------------- |
| a key reads backwards (lit until pressed)                  | `keys_active_low`                                                                           |
| all segments lit on a blank digit, or digits look inverted | `seven_segment_active_low`                                                                  |
| one segment or LED wrong, or two swapped                   | a location in `pins.ml`, or bus order                                                       |
| a digit reads a wrong but consistent pattern               | segment order in the bus                                                                    |
| scanner stops short of the end                             | `num_leds` smaller than the bank                                                            |
| a blinker on another clock input is dark                   | that clock's `Clock.port` or pin                                                            |
| nothing works but the compile passed                       | `primary_clock`'s location, or the power-on reset never releasing because the clock is dead |

Then persistence. `flash` erases whatever the configuration device holds:

```bash
make -C examples/myboard/board_tour flash
```

On a Cyclone this converts to a `.jic` and writes it through a serial flash loader:

```
Info: Command: quartus_pgm -c 1 -m JTAG -o IPV;board_tour.jic@1
Info (209044): Erasing ASP configuration device(s)
Info (209023): Programming device(s)
Info (209021): Performing CRC verification on device(s)
Info (209011): Successfully performed operation(s)
```

Power the board off and on, with any RUN/PROG switch in RUN, and confirm it powers up running the design.

### The PLL and memory

The board tour doesn't use any PLL or memory (aside from registers), so verify those with a throwaway project outside the repository or in a separate example project. Install quartzite into a scratch prefix and use `init`:

```bash
dune build @install
dune install --prefix "$PREFIX"
export PATH="$PREFIX/bin:$PATH" OCAMLPATH="$PREFIX/lib"
cd /mnt/c/Users/<you>/AppData/Local/Temp/verify-myboard
quartzite init verify -board myboard
cd verify && rm -rf test
```

Replace `verify.ml` with a design that derives a clock and reads a ROM with known contents:

```ocaml
module Board = Design.Make (Quartzite_myboard.Myboard)
open Board
module Pll = Device.Pll

let config =
  Pll.Config.create
    ~input:primary_clock
    ~outputs:[ Pll.Output.create ~frequency_hz:25_175_000 () ]
    ()
  |> Or_error.ok_exn
;;

let blinker ~domain =
  let tick = Utilities.With_domain.strobe_hz ~domain ~hz:1.0 in
  reg_fb (Domain.reg_spec domain) ~enable:tick ~width:1 ~f:( ~: )
;;

let contents = Array.init 256 ~f:(fun a -> Bits.of_int ~width:8 (((7 * a) + 3) land 0xff))

let create scope (i : Signal.t I.t) =
  let pll = Pll.create ~instance:"pixel_pll" scope config ~clock:i.clock ~areset:i.clear in
  let system = blinker ~domain:(primary_domain i) in
  let pixel = blinker ~domain:(List.hd_exn pll.domains) in
  let address = i.switches.:[7, 0] in
  let rom = Memory.rom ~name:"pattern" scope ~contents ~clock:i.clock ~address in
  { empty_output with
    leds = concat_msb [ pll.locked; zero (num_leds - 3); pixel; system ]
  ; seven_segment =
      Displays.of_alist
        (module Signal)
        ~count:num_seven_segment
        [ 0, Seven_segment.display_hex ~digits:2 rom
        ; 2, Seven_segment.display_hex ~digits:2 address
        ]
  }
;;
```

with `main.ml` as `let () = Verify.Board.main Verify.create`, then `dune build @bitstream`.

For the PLL: the timing report's Clocks panel gives the counters Quartus built. They must equal `Pll.Config.factors config`, which is `[ 145, 288 ]` for this request:

```bash
grep -n "; Clocks " -A8 _build/default/quartus/build/output_files/verify.sta.rpt
```

```
; pixel_pll|auto_generated|pll1|clk[0] ; Generated ; 39.724 ; 25.17 MHz ; ... ; 288 ; 145 ; ...
```

Different factors mean the megafunction solved for other counters, so the VCO or detector range in `Pll.Make` is wrong for the family.

For the memory: the fit report shows the block count and the `.mif`:

```
; M9Ks                                        ; 1 / 432 ( < 1 % )           ;
; altsyncram:pattern|...|ALTSYNCRAM ; M9K  ; ROM  ; ... ; pattern.mif ;
```

The denominator reveals the value for `block_ram_blocks`. A fitter error about memory initialisation means `memory_initialisation_assignments` needs a setting for the memory in question.

### `init`, from nothing

The last check repeats what a user does: a project from `init`, outside the repository, as generated.

```bash
cd /mnt/c/Users/<you>/AppData/Local/Temp/myboard-init
quartzite init blink -board myboard
cd blink
dune build
dune runtest
dune build @bitstream
quartzite program -sof _build/default/quartus/build/output_files/blink.sof
```

The generated design mirrors the switches on the LEDs, counts seconds on HEX1:HEX0, and holds the count while key 0 is pressed. All four commands must succeed with no edits, to ensure a user of quartzite can use it on their board.

### Host access over JTAG

[Host communication](../../guides/host-communication.md) describes four ways a host reaches a running design over the programming cable: `Jtag_master`, `Probe`, `Jtag_uart`, and the HIL harness built on `Jtag_master`. Two things decide whether they work on a new board:

- The device must have an SLD hub, which every Intel FPGA with JTAG does. Probes are `altsource_probe` instances. The JTAG master and the UART are Platform Designer systems that quartzite writes as a `.qsys` and Quartus generates during analysis and synthesis.
- The `.qsys` takes the family and part from the board: `Family.to_string` for the family, `Board_intf.S.device` for the part, and the part's last digit as the speed grade. A new family whose `to_string` is not Platform Designer's spelling should fail in the generation step, near the start of analysis and synthesis. A part whose ordering code does not end in its speed grade needs `speed_grade` in `jtag_master.ml` and `jtag_uart.ml` changed.

Port one or more of the host examples to your board and run each. You can work by copying the DE2-115 directories, changing the board module, the library names and the paths, and set the message policy reasons from your first compile:

```bash
cp -r examples/de2_115/jtag_registers examples/myboard/   # then edit as below
```

| File       | Change                                                           |
| ---------- | ---------------------------------------------------------------- |
| `*.ml`     | `Quartzite_de2_115.De2_115` to your board module                 |
| `dune`     | the board library, and suffix every library name with your board |
| `main.ml`  | the library name, and the reasons in the message policy          |
| `Makefile` | the example path, and `FLASH_TARGET` if your board needs it      |

Then, with the board attached:

```bash
make -C examples/myboard/jtag_registers program host
make -C examples/myboard/probe_counter program host
make -C examples/myboard/jtag_console program terminal
```

| Example          | Passes when                                                                                                                         |
| ---------------- | ----------------------------------------------------------------------------------------------------------------------------------- |
| `jtag_registers` | the LEDs walk, `LEDs read back as` matches what was written, and the block RAM shows 0 mismatches                                   |
| `probe_counter`  | `count` rises about 16 times faster at rate 16 than at rate 1, and `cycles` rises by about the primary clock's frequency per second |
| `jtag_console`   | the greeting appears, what you type echoes, Enter starts a new line, and HEX1:HEX0 show the last byte                               |

`nios2-terminal` reads keys only from a real terminal, so run the console check by hand. system-console's `bytestream` service sends and receives the same bytes from a script, as per [Host communication](../../guides/host-communication.md#a-console-jtag_uart).

Each compile also checks two things for you: the JTAG pins (`altera_reserved_tdi`, `_tms` and `_tdo`) are constrained, which shows as 0 unconstrained ports in the timing report, and the IP's warnings are covered by `Jtag_master.message_policy`, `Probe.message_policy` and `Jtag_uart.message_policy`.

### Hardware-in-the-loop tests

[Hardware-in-the-loop tests](../../guides/hardware-in-the-loop.md) run one suite, written against `Board_intf.Runtime`, against `Board_sim` and against the board running a HIL build. A port adds its board tour's suite and runs it on the board.

\*\*The board must fit the harness. `Hil` gives each board the same register map: magic, layout, switches, keys, LEDs, then one register per display. Each of switches, keys and LEDs is one 32-bit register, and the map has 16 words. So a board can have up to 32 switches, 32 keys, 32 LEDs and 11 displays, and up to 255 of each fits the `layout` word. A board past those limits raises when the HIL build elaborates. Raising `address_bits` in `hil.ml`, or splitting a bank across registers, is a change to core, and [When the board does not fit the abstraction](before-you-start.md#when-the-board-does-not-fit-the-abstraction) applies.

### 1. Write the suite

Write the suite in `test_hardware/shared.ml`, from the checks already there. Each check sets inputs, waits `settle`, and asserts on settled outputs, so it passes on a board that runs the whole time:

```ocaml
(* The MyBoard board tour: SW0 down mirrors the switches onto the LEDs, KEY1 blanks
   them, and HEX3 to HEX0 show the switches in hex. *)
let myboard_board_tour
  (type a)
  (runtime : (module Board_intf.Runtime with type t = a))
  (t : a)
  =
  let pattern = 0x3A6 in (* SW0 down: the mirror mode *)
  switches_mirror runtime t ~pattern;
  key_blanks_leds runtime t ~key:1 ~pattern;
  displays_show runtime t ~pattern ~expected:[ 2, '3'; 1, 'A'; 0, '6' ]
;;
```

Pick `pattern` so each display shows a different character, and so a swapped pair of switches or digits fails. Only use checks that hold for your board tour. Write a new check in `shared.ml` for a behaviour the existing ones do not cover, and keep it to settled state: never assert on a scanner's position or a counter's value at a moment.

### 2. Run it in simulation in `dune runtest`

In `test/test_shared_board_tour.ml`:

```ocaml
let%expect_test "the MyBoard board tour suite passes in simulation" =
  let module Sim = Board_sim.Make (Quartzite_myboard.Myboard) in
  let sim =
    Sim.create_simple
      ~clock:(slow Quartzite_myboard.Myboard.primary_clock)
      (Board_tour_myboard.Board_tour.create
         ~spec:(slow Quartzite_myboard.Myboard.primary_clock))
  in
  Sim.release_reset sim;
  Shared.myboard_board_tour (module Sim) sim;
  [%expect {| |}]
;;
```

An empty expectation is a pass: a failing check raises and prints what it read. Add `quartzite_myboard` and `board_tour_myboard` to `test/dune`.

### 3. Add the board to the `@hardware` runner

In `test_hardware/test_board_tour.ml`, and its two libraries to the executable's `libraries` in `test_hardware/dune`:

```ocaml
module Myboard = Run (Quartzite_myboard.Myboard)

(* in [let () = ...], after the other boards' simulation runs *)
Shared.myboard_board_tour
  (module Myboard.Sim)
  (Myboard.sim
     (Board_tour_myboard.Board_tour.create ~spec:(slow Quartzite_myboard.Myboard.primary_clock)));
report ~board:"MyBoard" ~backend:"simulation";

(* and in the [Ok toolchain] branch *)
(match Myboard.hardware toolchain (Board_tour_myboard.Board_tour.create ?spec:None) ~project:"board_tour" with
 | None -> skip ~board:"MyBoard" "no board attached"
 | Some (Error error) -> fail ~board:"MyBoard" error
 | Some (Ok board) ->
   Shared.myboard_board_tour (module Myboard.Hardware) board;
   Myboard.Hardware.close board;
   report ~board:"MyBoard" ~backend:"hardware")
```

`Run.hardware` finds the board by `Device.jtag_idcode`, emits a HIL build of the design into `_build/default/test_hardware/build/<board>`, compiles it, programs it, and checks its `magic` and `layout` registers before the suite runs.

### 4. Run it with the board attached:

```console
$ dune build @hardware
DE10-Lite, simulation: passed
DE2-115, simulation: passed
MyBoard, simulation: passed
DE10-Lite, hardware: skipped, no board attached
DE2-115, hardware: skipped, no board attached
compiling a HIL build in .../_build/default/test_hardware/build/myboard
MyBoard, hardware: passed
```

Put this output in the pull request. A failure prints the check, what it read and what it expected:

```
("Shared board test failed" (test switches_mirror) (what leds) (actual 0)
 (expected 422))
```

| Failure on hardware only                                                            | Likely cause                                                                                 |
| ----------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------- |
| `program` errors with "not running a HIL build for this board" and a `layout` value | the board's counts in `Basic` differ from the build, or a stale `.sof`                       |
| `program` errors with "No JTAG master found"                                        | the HIL build did not program, or the SLD hub is missing                                     |
| a display check reads `None`                                                        | segment order in the bus, or `seven_segment_decimal_point`                                   |
| the mirror check fails with a consistent wrong value                                | switch or LED bus order in `pins.ml`                                                         |
| a check passes in simulation and fails at random on the board                       | the check asserts on something that is still moving, or `settle` is too short for the design |

A HIL build ignores the physical switches and keys, and the host drives them. Flipping a switch during the run has no effect. The LEDs and displays still show what the design drives, so you can watch the suite run in real time.

Also run `make -C examples/myboard/board_tour hil` once. It builds a HIL bitstream through the example's own `main` and message policy, into `build-hil/`, and checks the `-hil` flag combines `Hil.message_policy` in.
