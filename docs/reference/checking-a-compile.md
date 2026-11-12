# Checking a compile

`-compile` prints what Quartus reported:

```
compiled
resources
  logic elements 113 / 49,760 (< 1%)
  registers      47
  memory bits    0 / 1,677,312 (0%)
  multipliers    0 / 288 (0%)
  pins           73 / 360 (20%)
  plls           0 / 4 (0%)
timing
  clk50      fmax 218.25 MHz (restricted 218.25), worst setup 15.418 ns, worst hold 0.152 ns
    Fast 1200mV 0C         clk50    setup 18.080   hold 0.152
    Slow 1200mV 0C         clk50    setup 15.761   hold 0.312
    Slow 1200mV 85C        clk50    setup 15.418   hold 0.347
worst paths
  hold  clk50       0.152 ns  _144 -> _144  (Fast 1200mV 0C)
  hold  clk50       0.152 ns  _137[3] -> _137[3]  (Fast 1200mV 0C)
  hold  clk50       0.152 ns  _137[1] -> _137[1]  (Fast 1200mV 0C)
  hold  clk50       0.153 ns  _137[0] -> _137[0]  (Fast 1200mV 0C)
  hold  clk50       0.157 ns  _67[0] -> _67[0]  (Fast 1200mV 0C)
area by entity
  |de10_lite_top                             112 logic,    47 registers,      0 memory bits
```

The paths come from the panels the timing analyser writes per clock and corner, which the generated `.qsf` turns on. `Report.worst_paths` returns them worst first, five by default, and `assert_meets_timing` puts the failing ones in its error.

The area table has one row per module in the synthesis hierarchy. A design compiled as a single module is one row. Wrap it in `User_application.hierarchical` and each part is counted separately.

`Toolchain.compile` returns a `Report.t`:

```ocaml
let report = Toolchain.compile toolchain ~dir ~project |> ok_exn in
Report.assert_meets_timing report;
Report.assert_fully_constrained report;
Report.assert_fits_within_fraction report ~fraction:0.9
```

An absolute budget is the other form:

```ocaml
Report.assert_fits_within report { Capacity.logic_elements = 200; registers = 100;
                                   memory_bits = 0; multipliers = 0; pins = 0; plls = 0 }
```

A zero in the budget means "no limit for this one", not "must use none".

The part's own numbers are on the device as `Capacity.t`, so a check can run before a compile:

```ocaml
De10_lite.Device.capacity.logic_elements   (* 49_760 *)
```

The two are independent statements about the same part, and `Report.assert_capacity_matches report De10_lite.Device.capacity` puts one against the
other.

## The same gates from the command line

Every assertion above is a flag on `compile` and on `report`, so a build can be failed without writing a program:

```
quartzite report -dir build/output_files -project blinker \
  -meets-timing -fully-constrained -max-fraction 0.9 \
  -pins-honoured -board de10_lite
```

| flag                                                                                                            | assertion                                                                                     |
| --------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------- |
| `-meets-timing`                                                                                                 | `assert_meets_timing`                                                                         |
| `-fully-constrained`                                                                                            | `assert_fully_constrained`                                                                    |
| `-max-logic-elements N`, and `-max-registers`, `-max-memory-bits`, `-max-multipliers`, `-max-pins`, `-max-plls` | `assert_fits_within`, with the flags given as the budget and the rest left at "no limit"      |
| `-max-fraction F`                                                                                               | `assert_fits_within_fraction`                                                                 |
| `-pins-honoured`                                                                                                | `assert_pins_honoured` against the pins of `-board`'s table that the project's `.qsf` assigns |
| `-allow CODES`, `-policy FILE`                                                                                  | `assert_no_unexpected_messages`                                                               |

Each prints what the assertion says and exits 1. `-pins-honoured` is the one that needs `-board`, because the board's table is the other half of the comparison. A design has no port for a pin it does not use, so the gate compares only the pins the project's `.qsf` assigns. `quartzite report` reads that `.qsf` from the directory above `-dir`: the one `-project` names, or the only `.qsf` there. If `-project`'s `.qsf` is missing, or there is no `-project` and the directory holds none or several, the command fails. `quartzite compile` reads the `.qsf` it has just written.

## A baseline to compare against

`-save-baseline` writes the figures of a build to a file to commit beside the design:

```
$ quartzite report -dir build/output_files -project blinker -save-baseline blinker.baseline
$ cat blinker.baseline
((resources
  ((logic_elements ((used 113) (available (49760))))
   (registers ((used 47) (available ())))
   (memory_bits ((used 0) (available (1677312))))
   (multipliers ((used 0) (available (288))))
   (pins ((used 73) (available (360)))) (plls ((used 0) (available (4))))))
 (timing
  (((clock clk50) (fmax_mhz (218.25)) (restricted_fmax_mhz (218.25))
    (setup_slack_ns (15.418)) (hold_slack_ns (0.152))))))
```

`-baseline FILE` compares a later build against it and prints what moved, whether or not anything failed:

```
$ quartzite report -dir build/output_files -project blinker -baseline blinker.baseline
figure                         baseline          new        delta
logic elements                      113          200          +87  regression: 77.0% above the baseline, tolerance 5.0%
registers                            47           47           +0
memory bits                           0            0           +0
multipliers                           0            0           +0
pins                                 73           73           +0
plls                                  0            0           +0
clk50 fmax (MHz)                 218.25       160.00       -58.25  regression: 26.7% below the baseline, tolerance 5.0%
clk50 setup slack (ns)           15.418       15.418       +0.000  not gated
clk50 hold slack (ns)             0.152        0.152       +0.000  not gated
2 figures regressed, marked above
```

`-tolerance F` is how far a figure may move, as a fraction of the baseline figure, and defaults to 0.05. Resource counts are gated upwards and Fmax downwards. Slack per clock is recorded and printed.

Quartus 18.1 repeats its own numbers exactly, so the tolerance is not for run-to-run noise. Compiling the board tour twice unchanged gave 207.86 MHz both times, and so did a third compile with `NUM_PARALLEL_PROCESSORS` moved from `ALL` to 1. The tolerance is for the edits between two baselines: an unrelated change moves the placement and may move Fmax.

A baseline taken on another part is refused, not compared, since the fit report's denominators no longer describe the same device. `Baseline` is the same thing from OCaml: `of_report`, `save`, `load`, `diff` and `assert_no_regression`.

## Warnings you have not looked at

Quartus writes a structured record of every message it emitted into `db/<project>.<stage>.qmsg`: the severity, the numeric code Intel's documentation indexes by, the tool, and the text. `Report.messages` carries them, and a `Message_policy.t` says what the build does about each one:

```ocaml
let message_policy =
  Message_policy.create
    [ Message_policy.allow
        13024
        ~because:"output pins stuck at VCC or GND: the segments this design never lights"
    ; Message_policy.ignore_
        13410
        ~because:"one line per tied-off segment, and this design blanks two displays"
    ; Message_policy.error
        276027
        ~because:"this design does read the address it is writing"
    ]
;;

let () = Board_tour.Board.main ~message_policy Board_tour.create
```

A policy has two parts. `fail_at` is the severity floor, `Warning` unless a design moves it: any message at or above it whose code no rule names fails the build. A rule then overrides the floor for one code:

| rule      | printed              | fails the build            |
| --------- | -------------------- | -------------------------- |
| `allow`   | yes, with its reason | no                         |
| `ignore_` | no                   | no                         |
| `error`   | yes, with its reason | yes, whatever the severity |

So `Message_policy.create ~fail_at:Critical_warning []` prints plain warnings and fails only on a critical one, which suits a design under development. `allow` is the flat allowlist. `ignore_` is for a code that is emitted many times per compile, such as 13410's one line per tied-off output. `error` is for a code Quartus calls benign that is not benign here: 276027, the read-during-write warning, is nothing in a design that never reads what it writes and a bug in one that does.

Every rule carries `~because`, and the reason is printed beside every message it matched, so a build log reads:

```
messages
  Warning (169177): 15 pins must meet Intel FPGA requirements for 3.3-, 3.0-, and 2.5-V
    interfaces. [Fitter] (allowed: AN 447, the 3.3 V interface note. The board runs its
    I/O at 3.3 V, so every design on it emits this)
```

The policy belongs to the design, not to quartzite: a code that is benign in one design may be a real problem in another. Omit `~message_policy` and the messages are printed and nothing is checked, so a design with nothing of its own to say passes `Message_policy.empty`.

A design says only what it causes itself. `main` combines two more policies in, with the design's rules last so it can override either:

- `Message_policy.always_allowed`, what any compile driven by this library emits (292013, LogicLock under Quartus Prime Lite)
- the board's `message_policy`, what every design on that board emits. On both DE boards that is 169177, the AN 447 note for their 3.3 V I/O

`Report.assert_no_unexpected_messages` applies neither.

From the command line there is no OCaml to write the policy in, so `quartzite check`, `compile` and `report` take `-policy FILE`, a sexp. E.g.,:

```
((fail_at Critical_warning)
 (rules
  (((code 13410) (action Ignore)
    (because "one line per tied-off segment, and the design blanks two displays"))
   ((code 15610) (action Error)
    (because "an input that drives nothing is a wiring mistake in this design")))))
```

`fail_at` may be left out, in which case it is `Warning`. `-allow CODES` is the shorthand for a list of `Allow` rules with no reason against any of them, and given both the file is the base and `-allow` adds to it.

Three important details:

- Slacks are the worst across every corner: not only the slow one. In the report at the top of this page the worst hold is 0.152 ns at the _fast_ corner, while both slow corners are comfortably above it. Checking the slow model alone is how hold violations get missed.
- `unconstrained_paths` is worth reading even when timing passes. A path that isn't constrained isn't analysed, so a design can report closure while much of it was never looked at. `Report.assert_fully_constrained` turns that into a build failure. It is a separate assertion from `assert_meets_timing` because a design under development often has unconstrained I/O by design, and one assertion failing on both would get dropped along with the timing check worth keeping.
- An analysis that produced nothing does not pass. Every timing figure is a `float option`, and `assert_meets_timing` raises on a report with no clocks in it and on a clock with no setup or hold summary, with a different message from the one for negative slack.

## Pins Quartus placed

The conformance suite checks that the Verilog ports and the `.qsf` targets are the same set, but it runs before the compile. An assignment the names a port that is not in the generated Verilog may be dropped by Quartus without an error, and the design still builds with a signal on the wrong pin or on no pin at all.

`output_files/<project>.pin` is the fitter's record of what every pin of the package ended up as, and comparing it against the board's own table closes that gap:

```ocaml
Report.assert_pins_honoured report Quartzite_de10_lite.De10_lite.Pins.all
```

Every pin has to be there, at the location the board named, with the I/O standard it named, and marked as a user assignment. Anything else raises:

```
("Quartus did not honour every pin assignment"
 ((ledr[0] (Placed_elsewhere (asked C14) (placed A8)))))
```

`Report.pin_assignments` is the whole file, including the unused, reserved and dedicated pins, each with its I/O bank.

`Report.of_output_dir` reads an existing `output_files` directory if you already have a compile. Pass `~db_dir` as well to pick up the messages, which live in the project's `db/`, not in `output_files/`, and `~project` to say whose reports to read. Without `~project` the directory must hold one project's reports and no more: two revisions or two examples sharing an output directory is an error.

## Expected output

A clean DE10-Lite compile reports no errors and no critical warnings. Several warnings always appear and should not be chased. Every compile of the board tour reports these codes, and its `main.ml` allows them:

| Code         | What it is                                                                                                                                                                                |
| ------------ | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 169177       | AN 447: the 3.3 V pins on the top level. Every DE10-Lite design emits it. In the board's `message_policy`.                                                                                |
| 292013       | LogicLock needs a subscription licence and this is Quartus Prime Lite.                                                                                                                    |
| 13024, 13410 | Output pins stuck at VCC or GND: the segments of a display the design never lights.                                                                                                       |
| 15714        | Incomplete I/O assignments: the fitter's I/O Assignment Warnings panel lists every output as "Missing drive strength", which the pin table does not set. In the board's `message_policy`. |

21074 and 15610 (an input pin that drives no logic) do not appear for a pin the design does not read, since such a pin has no port on the Quartus project's top level module. See [Pins a design does not use](quartus-project.md#pins-a-design-does-not-use).

Anything else is worth reading. `Report.assert_no_unexpected_messages` turns that into a build failure, described under [Warnings you have not looked at](#warnings-you-have-not-looked-at).

## I/O banks

Every pin in one I/O bank runs off that bank's VCCIO, so a bank cannot hold pins at two different supply voltages. If conflicted, the fitter stops several minutes into a compile:

```
Error (169027): Pin hex1[1] is incompatible with I/O bank 6.  Pin uses I/O standard
3.3-V LVTTL, which has a VCCIO requirement incompatible with that bank's VCCIO setting
or other pins that use I/O standard 2.5 V.
Error (171000): Can't fit design in device
```

The pin table and the bank each pin sits in are both static data, so the same check runs when the board is linked. Setting the DE10-Lite's `clock2_50` to `Volts_2v5` fails `dune runtest` with:

```
("Board's pin table cannot be fitted" (board DE10-Lite)
  "I/O bank 6 has pins requiring different supply voltages\
 \n  3.3 V: hex1[1] (PIN_D18), and 29 others\
 \n  2.5 V: clock2_50 (PIN_N14)")
```

`Board.Make` runs it, so nothing even has to be called. It compares supply voltages rather than I/O standards: 3.3-V LVTTL, 3.3-V LVCMOS and 3.3 V Schmitt Trigger share a bank on the real board. `Io_bank.check` is the function, and it also rejects a pin assigned to a location the package has no signal pin at.

Which pin is in which bank comes from the device module, as `Device_intf.pin_banks`. The data is generated from the `.pin` file of any compile, which lists every pin of the package including the ones the design does not use:

```bash
dune exec tools/extract_banks.exe -- <file>.pin Banks_10m50daf484 \
  > src/devices/max10/banks_10m50daf484.ml
```

A device module with no bank map says `None` and the check is skipped, so a new device is not blocked on producing one.
