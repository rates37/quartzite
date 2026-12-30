# Building and programming

## Two ways to build

In a project from `quartzite init`, use dune:

```bash
dune build @bitstream
quartzite program -sof _build/default/quartus/build/output_files/hello.sof
```

`@bitstream` runs `main.exe -emit-project build -compile`. It writes the Verilog and the Quartus project into `_build/default/quartus/build/` and compiles it. dune only reruns it if the design changes.

After a compile of the `hello` project from `quartzite init`, the directory holds the following, (excluding Quartus' databases `db/` and `incremental_db/`):

```
$ cd _build/default/quartus && tree -I 'db|incremental_db' build
build
├── de10_lite_top.v
├── de10_lite_top_pads.v
├── hello.qpf
├── hello.qsf
├── hello.sdc
├── output_files
│   ├── hello.asm.rpt
│   ├── hello.done
│   ├── hello.fit.rpt
│   ├── hello.fit.smsg
│   ├── hello.fit.summary
│   ├── hello.flow.rpt
│   ├── hello.jdi
│   ├── hello.map.rpt
│   ├── hello.map.summary
│   ├── hello.pin
│   ├── hello.pof
│   ├── hello.sld
│   ├── hello.sof
│   ├── hello.sta.rpt
│   └── hello.sta.summary
└── quartzite-manifest.txt
```

quartzite writes the files at the top: the two Verilog modules, the project files, and `quartzite-manifest.txt`, which lists those files with a hash of each, so `quartzite clean -all` deletes the ones not edited since and keeps everything else in the directory. Quartus writes/creates `output_files/`: the `.sof` that `program` takes, a `.pof` on a MAX 10 (`.jic` for Cyclone IV), and a report from each stage (`map` for synthesis, `fit` for place and route, `asm` for the assembler, `sta` for timing). [What quartzite generates](concepts.md#what-quartzite-generates) explains the two Verilog modules.

In this repository's examples, use the Makefile:

```bash
make -C examples/common/board_tour compile  # build only
make -C examples/common/board_tour program  # build then program
make -C examples/common/board_tour flash  # build then write the flash
```

Use dune for your own designs, since it is what `init` sets up and it knows when a rebuild is needed. The Makefiles inefficiently rebuild every time.

To try a change quickly, `quartzite check` runs synthesis alone. It catches most errors in the design and the pin assignments in a fraction of the time a compile takes.

```bash
dune exec ./main.exe -- -emit-project build -project hello
quartzite check -dir build -project hello
```

## Program or flash

|                                        | `program`                                         | `flash`                              |
| -------------------------------------- | ------------------------------------------------- | ------------------------------------ |
| How the design is put on the board     | directly into the FPGA's configuration, over JTAG | into the board's configuration flash |
| How long the design remains programmed | until the board loses power                       | until it is flashed again            |

```bash
quartzite program -sof path/to/design.sof
quartzite flash -sof path/to/design.sof
```

Use `program` while working on a design. Only flash a design you want the board to run at power-up. Flash memory has a limited number of program-erase cycles, and it is slow to write. `flash` picks the flash image that the board uses, so you don't need to specify one manually. E.g., `.pof` for a MAX10, which has flash memory inside the FPGA, and `.jic` for a Cyclone IV, where the flash is a separate(external) chip.

On a MAX 10, `flash` also erases the [user flash](../guides/user-flash.md), so data a design saved there would be lost. `program` does not.

Both find the board by the ID of the FPGA on the JTAG chain.

## Reading the result

A compile ends with a summary. With dune, it is printed above Quartus' full log:

```
compiled
resources
  logic elements 71 / 49,760 (< 1%)
  registers      42
  memory bits    0 / 1,677,312 (0%)
  ...
timing
  clk50      fmax 196.58 MHz (restricted 196.58), worst setup 14.913 ns, worst hold 0.156 ns
...
messages
  Warning (169177): 13 pins must meet Intel FPGA requirements for 3.3-, 3.0-, and 2.5-V interfaces. ...
```

A compile succeeds even if timing requirements are not met. To make it fail, read the report with
`-meets-timing`:

```bash
quartzite report -dir _build/default/quartus/build/output_files -project hello -meets-timing
```

The reports are in the project's `output_files/` directory (`_build/default/quartus/build/output_files/` in a project created with `quartzite init`). `quartzite report` prints the summary again without recompiling. See [Checking a compile](../reference/checking-a-compile.md) for all gates it can apply (timing, area, unconstrained paths and a saved baseline).

## Warnings

Quartus prints dozens of warnings on a normal compile. Most are expected. An output tied to a constant is a warning, as is the 3.3 V note every DE10-Lite design emits. quartzite prints each one with its code under `messages`.

By default nothing is checked: a compile with any number of warnings succeeds. A design can instead give `main` a message policy, and the build then fails on any warning the policy does not allow:

```ocaml
let message_policy =
  Message_policy.create
    [ Message_policy.allow
        13024
        ~because:"output pins stuck at VCC or GND: the displays this design leaves dark"
    ]
;;

let () = Board.main_simple ~message_policy create
```

With a policy, a compile that fails on a new warning is working as intended: Quartus emitted a warning that the design might not have accounted for. If it is a real problem, fix the design. If it is expected or unimportant, add an `allow` with a description of the reason. The reason is printed beside the warning in every later build so the log can be self explanatory.

The board's own expected warnings, such as that 3.3 V note, are allowed by default, so a policy lists only what the design itself causes. `ignore_` hides a code instead of printing it. `error` fails on a code at any severity. [Checking a compile](../reference/checking-a-compile.md#warnings-you-have-not-looked-at) has the full policy, and `-policy FILE` for the command line.

## More than one board or cable

`quartzite cables` lists each cable and the devices on its chain:

```
1) USB-Blaster [USB-0]: 1. 10M50DA(.|ES)/10M50DC (0x031050DD)
```

With boards of different kinds plugged in, `program` and `flash` find the right one by its FPGA chip. If there are two boards of the same kind, they cannot infer the intended programming target, so `program` and `flash` will error, and list both. Specify one with the `-cable` command line option, by number or by name as `cables` prints it:

```bash
quartzite program -sof design.sof -cable 2
```

`-device-index N` picks the `N`th device on that cable's chain, counted from 1. A chain with more than one device has not been tested on hardware, and is not currently supported.

A board that is not found is also an error, and the output names what is on the chain:

```
("No device on the JTAG chain has the board's IDCODE" (expected 0x020F70DD)
 (chain ("1) USB-Blaster [USB-0]: 1. 10M50DA(.|ES)/10M50DC (0x031050DD)"))
 (hint
  "check the board is powered and its USB-Blaster is plugged in, or pass -cable and -device-index"))
```
