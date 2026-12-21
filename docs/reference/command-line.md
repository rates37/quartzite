# The command line

| command                                            | what it does                                                                                                                                                                                           |
| -------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `quartzite init DIR -board B`                      | write a new project, see [Your first design](../user/first-design.md)                                                                                                                                  |
| `quartzite check -dir D -project P`                | analysis and synthesis only (`quartus_map`)                                                                                                                                                            |
| `quartzite compile -dir D -project P`              | compile, running only the stages whose inputs changed, and print the report. `-force` runs every stage. See [Skipping what has not changed](#skipping-what-has-not-changed)                            |
| `quartzite estimate -dir D -project P`             | Fmax off an early placement: synthesis, `quartus_fit --early_place`, `quartus_sta`                                                                                                                     |
| `quartzite fit -dir D -project P`                  | the fitter alone (`quartus_fit`)                                                                                                                                                                       |
| `quartzite sta -dir D -project P`                  | timing analysis alone (`quartus_sta`) against the fit already there                                                                                                                                    |
| `quartzite assemble -dir D -project P`             | the assembler alone (`quartus_asm`): the bitstream from that same fit                                                                                                                                  |
| `quartzite program -sof F`                         | configure the FPGA over JTAG                                                                                                                                                                           |
| `quartzite flash -sof F`                           | write the design into configuration flash                                                                                                                                                              |
| `quartzite cables`                                 | the cables on the JTAG chain and the device each reaches                                                                                                                                               |
| `quartzite terminal`                               | nios2-terminal on the running design's `Jtag_uart`. `-cable` picks a cable, `-quit-after` quits after that many seconds. See [Host communication](../guides/host-communication.md#a-console-jtag_uart) |
| `quartzite report -dir D/output_files`             | the report of a compile that has already run                                                                                                                                                           |
| `quartzite sweep -dir D -project P -seeds 1,2,3,4` | compile once per fitter seed, ranked by Fmax                                                                                                                                                           |
| `quartzite simulate -dir D -project P`             | run the generated ModelSim testbench against the Verilog Quartus compiles                                                                                                                              |
| `quartzite archive -dir D -project P`              | write `P.qar`, the project and its sources in one file                                                                                                                                                 |
| `quartzite clean -dir D`                           | delete what a build left in the project directory                                                                                                                                                      |
| `quartzite boards`                                 | the boards quartzite supports, from each board module                                                                                                                                                  |
| `quartzite pins -board B`                          | a board's pin table, with the I/O bank of each pin                                                                                                                                                     |
| `quartzite pins -board B -check F`                 | compare a board's pin table against the pin assignments in the `.qsf` `F`                                                                                                                              |
| `quartzite import-qsf F`                           | a board's `pins.ml`, generated from the pin assignments in the `.qsf` `F`                                                                                                                              |
| `quartzite doctor`                                 | the Quartus install, whether it can build here, and the JTAG chain                                                                                                                                     |
| `quartzite version`                                | the quartzite version, after the OCaml, Hardcaml and Core versions it was built with. `-version` prints the version alone                                                                              |

Flags take one dash, as they do for an example's executable, and `-help` lists them for any command. `-allow CODES` on `check`, `compile` and `report` fails on a warning if that warning code is not in the list. `-policy FILE` reads the whole message policy out of a sexp when the list is not enough. `-quartus-root DIR` works as it does for `main`.

`compile` and `report` take the rest of the build gates as flags too: `-meets-timing`, `-fully-constrained`, `-max-fraction`, `-max-logic-elements` etc., and `-pins-honoured -board B`. `-save-baseline` and `-baseline` record a build's figures and compare a later build against them. See [Checking a compile](checking-a-compile.md).

`check` is the loop to iterate in. It runs in a fraction of the time of a full compile, and it catches most errors in the RTL and the `.qsf`.

## An example's executable

`main` gives every example the same command line:

| flag                | effect                                                         |
| ------------------- | -------------------------------------------------------------- |
| _(none)_            | writes Verilog to stdout                                       |
| `-emit-project DIR` | Verilog plus `.qsf`, `.sdc`, `.qpf`                            |
| `-compile`          | compile, running only the stages whose inputs changed          |
| `-force`            | with `-compile`, `-program` or `-flash`, run every stage       |
| `-estimate`         | Fmax off an early placement, with no full fit and no bitstream |
| `-fit`              | the fitter alone, over the netlist the last compile left       |
| `-sta`              | timing analysis alone, against the fit the last compile left   |
| `-assemble`         | the bitstream alone, from that same fit                        |
| `-program`          | compile then configure the board over JTAG                     |
| `-flash`            | compile then write the design into configuration flash         |
| `-quartus-root DIR` | use the Quartus install at `DIR` instead of looking for one    |

An example's `Makefile` wraps these flags as targets, e.g., `make compile` for `-compile`, and `make help` lists them. An example in `examples/common/` also takes `BOARD`, the board to build for with an id as `quartzite boards` prints it, e.g., `make compile BOARD=de2_115`. It writes that board's project into `build/<board>/`.

### A design's own arguments

A design built from parameters can add its own flags with `~extra_args`, in `Stdlib.Arg`'s `(key, spec, doc)` form. They are parsed before `create` runs, so `create` reads the references they set. `~project` gives the default project name as a `Lazy.t`, forced after parsing, so the name can follow those flags. `-project` still overrides it:

```ocaml
let period_ms = ref 500

let () =
  main_simple
    ~extra_args:[ "-period", Stdlib.Arg.Set_int period_ms, "MS  Blink period" ]
    ~project:(lazy (Printf.sprintf "blinker_%dms" !period_ms))
    (fun i -> Blinker.create ~period_ms:!period_ms i)
```

```
$ dune exec ./main.exe -- -period 250 -emit-project build -compile
```

`-help` lists the design's flags after `main`'s. A design flag with the same key as one of `main`'s, `-help` included, raises before anything is parsed and names the key. An argument without a flag still raises `"Unexpected argument"`. `Project.usage` returns the `-help` text, for a test.

Quartus' output goes to stderr line by line as it arrives, not at the end, so a compile shows its progress. `Toolchain.compile` takes `?on_output` to send it somewhere else, and `~on_output:ignore` for silence.

## Running one stage

A compile is four executables in order: `quartus_map` synthesises, `quartus_fit` places and routes, `quartus_sta` analyses timing, `quartus_asm` writes the bitstream. `check` is the first, `compile` is all four, and `fit`, `sta` and `assemble` are the other three run on their own against whatever the last compile left in the directory.

`sta` is the most useful. It re-analyses an edited constraint in seconds, against the fit already there, with no fitter re-run.

In general:

| If you changed                                  | Invalidates                                                      |
| ----------------------------------------------- | ---------------------------------------------------------------- |
| the RTL, or a `.qsf` assignment synthesis reads | everything: run `compile`                                        |
| a fitter setting or a pin assignment            | the fit, the timing analysis and the bitstream                   |
| the `.sdc` alone                                | the timing analysis: run `sta` to analyse the old fit against it |

`estimate` is the other direction, for an RTL change instead of a constraint change: synthesis, `quartus_fit --early_place`, and timing analysis. It skips the fitter, so the amount of time saved grows with the design. The Fmax it prints is an estimate off a placement made to be quick. There is no bitstream at the end, so a design close to its target still has to be fully compiled.

## Skipping what has not changed

`compile`, and `-compile`, `-program` and `-flash` on an example's executable, ask Quartus which stage is the first whose inputs changed since it last ran, and run from there. Quartus compares file contents, so re-emitting a project with the same contents changes nothing. Each prints one line when it skips a stage:

```
$ quartzite compile -dir build -project board_tour
skipped every stage, which Quartus reports current
compiled
resources
...
```

After a pin assignment changes:

```
skipped synthesis, which Quartus reports current. Running from the fitter
```

With nothing to run, the report of the last compile is read, printed, and checked again, so a changed message policy or gate still applies. A changed `.sdc` reruns every stage, as Quartus reports the `.sdc` among the project's sources. `-force` runs every stage without asking.

`dune build @bitstream` in a project `quartzite init` writes always runs every stage. dune clears the rule's output directory, Quartus' records included, before each run.

## Sending a project on, and deleting one

A quartzite project is generated, so the OCaml is the natural thing to send but might not be something a colleague or vendor support can open. `quartzite archive` writes the `.qar` Quartus restores with Project > Restore Archived Project:

```
$ quartzite archive -dir build -project board_tour
wrote build/board_tour.qar
```

It contains the `.qpf`, `.qsf`, `.sdc` and the Verilog. `-include-output` adds the compilation database and the output files, to reproduce one compile and not only the design.

`quartzite clean` deletes what a build left: `db/`, `incremental_db/`, `output_files/`, `qdb/`, `greybox_tmp/`, `simulation/`, and the `seeds/` a sweep compiles in. The generated project files stay, so the next compile doesn't need to re-emit. `-all` removes those as well.

Which files were generated comes from `quartzite-manifest.txt`, written beside them by `-emit-project` with an MD5 hash of each. A file edited since, and any file quartzite never wrote, is kept and reported:

```
$ quartzite clean -dir build -all
removed db/
removed output_files/
removed de10_lite_top.v
removed board_tour.qsf
removed board_tour.qpf
removed quartzite-manifest.txt
kept board_tour.sdc: changed since quartzite wrote it
```

`-force` deletes an edited file too, and is the only way to use `-all` on a directory with no manifest. A directory with no `.qpf` in it is refused, whatever the flags, so a mistyped `-dir` deletes nothing.

`flash` takes no image type. It reads the device from the `DEVICE` line of the project's `.qsf` and converts to the image that device loads, a `.pof` on MAX 10. Pass `-board` for a bitstream with no `.qsf` above it.

## Which device gets programmed

`program` and `flash` find the board by its JTAG IDCODE, `Device.jtag_idcode`, so neither needs a cable number or a position on the chain. The board comes from `-board`, or from the same `DEVICE` line `flash` reads. An example's `main` has the board in scope already, so `-program` and `-flash` there take no argument at all.

```
$ quartzite program -sof build/output_files/board_tour.sof -board de10_lite
programmed build/output_files/board_tour.sof
```

Nothing on the chain with that IDCODE is an error naming what was found:

```
$ quartzite program -sof build/output_files/board_tour.sof -board de2_115
("No device on the JTAG chain has the board's IDCODE" (expected 0x020F70DD)
 (chain ("1) USB-Blaster [USB-0]: 1. 10M50DA(.|ES)/10M50DC (0x031050DD)"))
 (hint
  "check the board is powered and its USB-Blaster is plugged in, or pass -cable and -device-index"))
```

Two boards of the same part plugged in at once is an error and lists both as the flags that would pick one. `-cable`, a number or a name as `quartzite cables` prints it, and `-device-index`, a position counted from 1 in chain order, override the search for any chain it cannot work out.

`quartzite doctor` prints the install, the build directory and the chain. Its output and what each line means are in [Installation](../user/installation.md#check-it). Use for bug reports.

`quartzite version` prints the versions to put in a bug report beside it:

```
$ quartzite version
ocaml 5.1.1
hardcaml v0.17.0
core v0.17.2
0.1.0
```

The list of boards is in `bin/boards/quartzite_boards.ml`, one entry per board. It is the only file shared between boards that a new board adds a line to. The examples in `examples/common/` read the same list, so a board added there can build each of them with `BOARD=`.

## Compile settings

A design that misses timing has two things to try. `Compile_settings` holds the ones a board-level design reaches for as variants, so the assignment name nor its exact value spelling has to be looked up. Quartus 18.1 rejects a `.qsf` holding either mistyped, with `Error (125036)` for a bad value and `Error (125048)` for a bad name, and stops before synthesis:

```ocaml
(* 207.86 MHz at the default settings, 212.68 MHz with this, at 27 more logic elements. *)
Build_inputs.contribute
  (Compile_settings.to_build_inputs ~optimisation_mode:Aggressive_performance ());
```

| setting              | assignment                                                                  | what it is for                                                                                         |
| -------------------- | --------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------ |
| `optimisation_mode`  | `OPTIMIZATION_MODE`                                                         | what synthesis and the fitter optimise for: Fmax, area or power                                        |
| `fitter_effort`      | `FITTER_EFFORT`                                                             | `Standard` runs the full fitter effort on a design that already meets timing. `Auto` stops early       |
| `register_retiming`  | `PHYSICAL_SYNTHESIS_REGISTER_RETIMING`                                      | moves registers across logic to balance an uneven pipeline                                             |
| `physical_synthesis` | `PHYSICAL_SYNTHESIS_COMBO_LOGIC`, `PHYSICAL_SYNTHESIS_REGISTER_DUPLICATION` | re-synthesises critical combinational logic, and duplicates a register with high fanout across the die |
| `auto_global_clock`  | `AUTO_GLOBAL_CLOCK`                                                         | off for a design that has run out of global networks and assigns them itself                           |
| `seed`               | `SEED`                                                                      | the same seed as below, so it is recorded beside the settings                                          |

The `Fitter Settings` table of `DIR/output_files/PROJECT.fit.rpt` lists every one of these with the value the fitter used and its default.

## Seeds

Sweep seeds after the settings, not before. The fitter places a design starting from a seed, and a design near its timing limit can meet timing on one seed and miss on the next. `sweep` compiles the project once per seed, several at a time, and ranks the results by the Fmax of the slowest clock:

```
  seed    slowest fmax    worst setup     worst hold
     2     221.290 MHz      15.481 ns       0.153 ns
     1     218.250 MHz      15.418 ns       0.152 ns
     4     215.050 MHz      15.350 ns       0.153 ns
     3     205.210 MHz      15.127 ns       0.152 ns

Fmax spread across seeds: 16.080 MHz
```

A build that depends on a seed cannot be reproduced unless the seed is recorded. Put it in the design, with the reason. For example:

```ocaml
(* Seed 2 was the only one of 1-8 to meet timing on the pixel clock. *)
Build_inputs.contribute (Build_inputs.seed 2);
```
