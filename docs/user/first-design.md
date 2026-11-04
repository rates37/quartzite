# Your first design

Once you have [installed quartzite](installation.md) this guide explains how to create a design for one of the supported boards. This guide includes generating a project, testing it, changing it, compiling it, and finally programming a board with it. Simulation doesn't need a Quartus install, so steps 1-3 will work on any machine. Step 4 onwards requires Quartus to be installed.

The commands here use `-board de10_lite`. For another board, use its id as shown in the output of the `quartzite boards` command:

```
$ quartzite boards
de10_lite: DE10-Lite
  device       10M50DAF484C7G, MAX 10
  counts       10 switches, 2 keys, 10 LEDs, 6 seven-segment displays
  ...
```

Note: If using a setup with a Windows-install of Quartus under WSL, your project should be generated/used under the `/mnt/c/...` directory. Quartus cannot build in a directory on the Linux side ([why](../reference/quartus-and-wsl.md#wsl)).

## 1. Generate the project

```bash
quartzite init hello -board de10_lite
```

```
wrote hello, a DE10-Lite project, into hello:
  dune-project
  dune
  hello.ml
  main.ml
  test/dune
  test/test_hello.ml
  quartus/dune
  .gitignore
  README.md

Next:
  cd hello
  dune build
  dune runtest
  dune build @bitstream
  quartzite program -sof _build/default/quartus/build/output_files/hello.sof
```

Generated files of note:

| File                 | Description                                                                                                          |
| -------------------- | -------------------------------------------------------------------------------------------------------------------- |
| `hello.ml`           | the design. In the generated template, the LEDs display the status of each switch and two HEX displays count seconds |
| `main.ml`            | turns the design into Verilog and a Quartus project                                                                  |
| `test/test_hello.ml` | tests that simulate the board                                                                                        |
| `quartus/dune`       | the rule that runs Quartus, kept out of a plain `dune build` because Quartus build times can be very long            |
| `dune`               | builds `hello.ml` as a library and `main.ml` as an executable                                                        |

Open `hello.ml`. The design is one function from the board's inputs `i` to its outputs:

```ocaml
let create ?spec (i : Signal.t I.t) =
  let domain = primary_domain ?spec i in
  let tick = Utilities.With_domain.strobe_hz ~domain ~hz:1.0 in
  let seconds =
    Utilities.With_domain.free_running_counter
      ~domain
      ~enable:(tick &: ~:(i.buttons.:(0)))
      ~width:8
  in
  { empty_output with
    leds = uresize i.switches num_leds
  ; seven_segment =
      Displays.of_alist
        (module Signal)
        ~count:num_seven_segment
        [ 0, Seven_segment.display_hex ~digits:2 seconds ]
  }
```

`tick` is high for one clock cycle each second. `seconds` counts the ticks except while button 0 is held. The output starts from `empty_output`, which is every output off, and sets the LEDs and the first two displays. `num_leds` and `num_seven_segment` come from the board, so the same code fits any board without modification. [Concepts](concepts.md) explains each part.

## 2. Build and test

```bash
dune build
dune runtest
```

Both print nothing when they pass.

`test/test_hello.ml` simulates the board. Here is one example test:

```ocaml
let%expect_test "the displays count seconds, and button 0 holds the count" =
  let sim = start () in
  Sim.elapse sim (Time_ns.Span.of_sec 3.5);
  printf "after 3.5 s: %s\n" (seconds sim);
  Sim.press sim 0;
  Sim.elapse sim (Time_ns.Span.of_sec 5.0);
  printf "held for 5 s: %s\n" (seconds sim);
  Sim.release sim 0;
  Sim.elapse sim (Time_ns.Span.of_sec 20.0);
  printf "20 s later: %s\n" (seconds sim);
  [%expect
    {|
    after 3.5 s: 03
    held for 5 s: 03
    20 s later: 17
    |}]
```

This is an expect test. The `[%expect]` block holds what the test printed last time it passed, and the test fails if the output changes. `17` is hexadecimal: 3 seconds plus 20 is 23, which is `0x17`.

The tests build the design against a 100 Hz clock instead of the board's 50 MHz, so a simulated second is 100 cycles. That is what `create ?spec` is for.

A test can also print an ascii visualisation of the whole board. `Sim.to_ascii` draws it as text. Add this to the end of `test/test_hello.ml`:

```ocaml
let%expect_test "the board, drawn" =
  let sim = start () in
  Sim.set_switches sim 0b1010011001;
  Sim.elapse sim (Time_ns.Span.of_sec 3.5);
  Sim.press sim 0;
  print_string (Sim.to_ascii sim);
  [%expect {| |}]
;;
```

The `[%expect]` block is empty, so the test fails and the `dune runtest` output shows what it actually printed. Run `dune promote` to fill the block in:

```ocaml
  [%expect
    {|
    SW    ▲▼▲▼▼▲▲▼▼▲      LEDR  ●○●○○●●○○●
    KEY   [ ] [*]         HEX   [ ][ ][ ][ ][0][3]
    |}]
```

Switches are drawn up (▲) or down (▼) and LEDs on (●) or off (○). Switch 9 is on the left, so the row reads the same as the binary literal, and how the row of LEDs appears on the real board. `[*]` is a pressed key, and each `[ ]` after `HEX` is one display, with HEX5 on the left. The LEDs copy the switches, and the displays show `03` because the count was held at 3 when button 0 was pressed.

[Testing](testing.md) has details on the rest of the simulator.

## 3. Change the design

Suppose you wanted to make button 1 reverse the direction of the 1Hz counting. Update/write the test first. Add this to the end of `test/test_hello.ml`:

```ocaml
let%expect_test "button 1 reverses the count" =
  let sim = start () in
  Sim.elapse sim (Time_ns.Span.of_sec 5.5);
  printf "after 5.5 s: %s\n" (seconds sim);
  Sim.press sim 1;
  Sim.elapse sim (Time_ns.Span.of_sec 3.0);
  printf "reversed for 3 s: %s\n" (seconds sim);
  [%expect
    {|
    after 5.5 s: 05
    reversed for 3 s: 02
    |}]
;;
```

Then run it. The design has not actually been changed yet, so it fails expectedly, and dune shows the difference between what the test expected and what it printed:

```
$ dune runtest
File "test/test_hello.ml", line 1, characters 0-0:
...
@@ -58,6 +58,6 @@ let%expect_test "button 1 reverses the count" =
   [%expect
     {|
     after 5.5 s: 05
-    reversed for 3 s: 02
+    reversed for 3 s: 08
     |}]
```

Now change the actual design. In `hello.ml`, replace the counter with a register whose next value depends on button 1:

```diff
   let seconds =
-    Utilities.With_domain.free_running_counter
-      ~domain
-      ~enable:(tick &: ~:(i.buttons.:(0)))
-      ~width:8
+    reg_fb
+      (Domain.reg_spec domain)
+      ~enable:(tick &: ~:(i.buttons.:(0)))
+      ~width:8
+      ~f:(fun count -> mux2 i.buttons.:(1) (count -:. 1) (count +:. 1))
   in
```

`reg_fb` is an 8-bit register that feeds its own value to `~f`. `~f` returns the count
minus one while button 1 is held, and plus one otherwise. `Domain.reg_spec domain` gives
the register the board's clock and reset. Run the tests again:

```bash
dune runtest
```

It should print nothing, indicating that all four tests passed.

## 4. Compile

From this section onwards, a Quartus install is required.

```bash
dune build @bitstream
```

This runs `main.exe` to write the Verilog top level and the Quartus project, and then runs a full Quartus compile flow(synthesis, place and route, timing analysis, and the bitstream generation). When it finishes, dune prints a summary, then Quartus' full log below it. Scroll up past the log to see the summary:

```
compiled
resources
  logic elements 71 / 49,760 (< 1%)
  registers      42
  ...
timing
  clk50      fmax 196.58 MHz (restricted 196.58), worst setup 14.913 ns, worst hold 0.156 ns
...
messages
  Warning (169177): 13 pins must meet Intel FPGA requirements for 3.3-, 3.0-, and 2.5-V interfaces. ...
  ...
```

The `messages` list is every warning Quartus gave. Most are expected for a design this small, such as the outputs it turns off. [Checking a compile](../reference/checking-a-compile.md) explains how to fail the build on a warning or on timing.

The project and its reports are in `_build/default/quartus/build/`, and the bitstream and reports in its `output_files/`. To print the summary again (without re-running the entire Quartus flow):

```bash
quartzite report -dir _build/default/quartus/build/output_files -project hello
```

## 5. Program the board

Plug the board in and ensure it is powered on.

```bash
quartzite program -sof _build/default/quartus/build/output_files/hello.sof
```

```
programmed _build/default/quartus/build/output_files/hello.sof
```

The board keeps the design until it loses power. `quartzite flash` with the same `-sof` writes it into configuration flash, so the board runs it at power-on. The `flash` command converts the `.sof` to the flash image itself (e.g., a `.pof` on a MAX 10, or a `.jic` on a Cyclone IV), so you do not need to build one manually. Note: flashing typically takes longer than programming, and the flash has a limited number of erase cycles.

## 6. Next Steps/Reading

- [Concepts](concepts.md)
- [Testing](testing.md)
- To use peripherals: [VGA](../guides/vga.md), [GPIO and headers](../guides/gpio-and-headers.md), [SDRAM](../guides/sdram.md), [the accelerometer](../guides/accelerometer.md), or the [index](../README.md) for the rest
- [The examples of working reference designs](../../examples/README.md)

## How the compile rule works

`quartus/dune` holds this rule:

```
(rule
 (targets
  (dir build))
 (deps ../main.exe)
 (action
  (run ../main.exe -emit-project build -project hello -compile)))

(alias
 (name bitstream)
 (deps build))

(rule
 (alias default)
 (action
  (progn)))
```

The target is the whole Quartus project directory, a dune directory target. Quartus writes `db/`, `incremental_db/` and a report per stage beside the bitstream, and a design can contribute additional files of its own such as a `.mif`. The last rule replaces the directory's default alias, which stops a `dune build` from starting a compile.

With `-emit-project`, `main` prints every file it wrote, which is the list to check against a rule that names files as targets:

```
emitted hello into build:
  de10_lite_top.v
  hello.qsf
  hello.sdc
  hello.qpf
  de10_lite_top_pads.v
  quartzite-manifest.txt
```

`quartzite-manifest.txt` is the list of those files with an MD5 of each. This is so that deleting the project with `quartzite clean` leaves anything you wrote or edited in that directory alone.
