# Tests

`test/` is one inline-test library. A new `test/*.ml` file is picked up automatically with nothing to register. Add both board and device libraries to its `dune`:

```lisp
 (libraries
  ...
  quartzite_cyclone4
  quartzite_de10_lite
  quartzite_de2_115
  quartzite_cli)
```

## The conformance suite: one line

`test/board_tests.ml` is a functor over `Board_intf.S`, and tests things that should be true on any board. If you added a new board, add a line for it at the bottom:

```ocaml
module _ = Make (Quartzite_de10_lite.De10_lite)
module _ = Make (Quartzite_de2_115.De2_115)
```

It checks, using the simulator and the generated output files:

- a pressed key reads 1 in the design, whatever the pin does, and the pin is driven the way that `keys_active_low` specifies
- a display reads back as the character the design drew, and does not read the same with the opposite polarity
- the decimal point is bit 7 and changes nothing else (for a board that has one)
- the power-on reset holds, releases once at the cycle the counter implies, and stays released
- a wrong-width output is rejected, naming the port
- a wrong display count is rejected, naming displays
- every location in the `.qsf` has an `IO_STANDARD`, every declared pin reached the `.qsf`
- and every clock has a `create_clock` in the `.sdc`
- the Verilog ports and the `.qsf` targets are the same set, and have matching widths
- each named clock reaches the design from the right port
- no location or port bit is assigned more than once
- every register in the top level, the power-on reset's included, is clocked by one of the board's oscillator ports
- the pin table agrees with `test/reference/<board>.qsf`

## The vendor reference

`check_reference_pin_table` looks for `test/reference/<sanitised_name>.qsf`. `Board.Make` derives `sanitised_name` from `name`, lowercased with non-alphanumerics as underscores (`DE2-115` becomes `de2_115`). The check only runs if the file exists, so a board with no reference project to reference from upstream doesn't need to explicitly opt out. Clearly record where the copy came from in its header:

```bash
REF=/mnt/c/intelFPGA_lite/18.1/University_Program/Computer_Systems/DE2-115/DE2-115_Computer/verilog/DE2_115_Computer.qsf
{ cat <<'EOF'
# DE2-115 reference pin assignments.
#
# Trimmed verbatim copy of the location and IO_STANDARD assignments from Intel's
# University Program reference project, which ships with Quartus Prime Lite at
#
#   University_Program/Computer_Systems/DE2-115/DE2-115_Computer/verilog/
#     DE2_115_Computer.qsf
#
# Vendored so the pin-table test runs without a Quartus install. Only assignment lines
# are kept, in their original order, and line endings are converted from CRLF.
#
EOF
tr -d '\r' < "$REF" \
  | grep -E "^set_location_assignment|^set_instance_assignment -name IO_STANDARD"
} > test/reference/de2_115.qsf
```

`Qsf` parses both the quoted form (`IO_STANDARD "2.5 V" -to SW[0]`) and the unquoted one (`IO_STANDARD LVDS -to HSMC_CLKOUT_N1`). It fails if the reference assigns a location with no standard, so if your vendor file has a new spelling of either line, the first run of `dune runtest` identifies which pin. In that case, extend the parser. Don't edit the vendored copy.

A disagreement looks something like:

```
(DE2-115
 (Disagrees (pin sw[3]) (board ((location PIN_AD28) (io_standard Volts_2v5)))
  (reference ((location PIN_AD27) (io_standard Volts_2v5)))))
```

## Golden constraint files

The generated `.qsf`, `.sdc`, `.qpf` and top-level `.v` are committed and diffed, so a change to the board or the generator shows as a reviewable diff. `test/gen_golden.ml` takes the board:

```ocaml
let (module B : Quartzite.Board_intf.S) =
  match board with
  | "de10_lite" -> (module Quartzite_de10_lite.De10_lite)
  | "de2_115" -> (module Quartzite_de2_115.De2_115)
  | other -> raise_s [%message "unknown board" ~_:(other : string)]
in
```

Add your board there, add it to the executable's libraries in `test/dune`, and add eight rules:

```lisp
(rule
 (with-stdout-to
  myboard.qsf.actual
  (run ./gen_golden.exe myboard qsf)))

(rule
 (alias runtest)
 (action
  (diff golden/myboard.qsf myboard.qsf.actual)))
```

and the same for `sdc`, `qpf` and `v`. The `.v` is the top level around a fixed design defined in `gen_golden.ml`, which drives every output. Create the goldens empty initially, then run `dune runtest`, read the diff, then `dune promote`:

```bash
touch test/golden/myboard.{qsf,sdc,qpf,v}
dune runtest
dune promote
```

What to look for in the `.qsf`: `FAMILY` and `DEVICE`, every pin with a location and a standard, peripheral groups under their own headings, and your extra assignments.

What to look for in the `.sdc`: one `create_clock` per clock input at the right period, and false paths over exactly the groups you meant:

```
create_clock -name clk50 -period 20.000 [get_ports clock_50]
create_clock -name clk50_2 -period 20.000 [get_ports clock2_50]
create_clock -name clk50_3 -period 20.000 [get_ports clock3_50]
derive_clock_uncertainty

set_false_path -from [get_ports {sw[*] key[*]}] -to [all_registers]
set_false_path -from * -to [get_ports {ledr[*] hex0[*] hex1[*] hex2[*] hex3[*] hex4[*] hex5[*] hex6[*] hex7[*]}]
set_false_path -from * -to [get_ports {ledg[*]}]
```

## `test/test_myboard.ml`: for board-specific tests

Copy the style of `test/test_de2_115.ml`. It has four kinds of content.

### Compile-time checks that nothing is sealed

These fail to compile, which is the whole point:

```ocaml
module De2_115 = Quartzite_de2_115.De2_115
module Board = Design.Make (De2_115)

module _ : Board_intf.S = De2_115

let _pll_identity (t : De2_115.Device.Pll.t) : Quartzite_cyclone4.Pll.t = t

let _peripheral_identity (o : Signal.t De2_115.Peripherals.O.t)
  : Signal.t Quartzite_de2_115.Peripherals.O.t
  =
  o
;;

let _drive_green_leds (i : Signal.t Board.I.t) : Signal.t Board.O.t =
  { Board.empty_output with
    peripherals = { green_leds = { leds = Signal.select i.switches 8 0 } }
  }
;;

let _third_clock_by_name (i : Signal.t Board.I.t) = i.other_clocks.clk3
```

### The board's facts

So a change to any of them is a diff that would get shown in the expect test output:

```ocaml
let%expect_test "identity and counts" =
  print_s
    [%message
      ""
        ~name:(De2_115.name : string)
        ~device:(De2_115.device : string)
        ~family:(Family.to_string De2_115.Device.family : string)
        ~block_ram:(Block_ram.to_string De2_115.Device.block_ram : string)
        ~block_ram_blocks:(De2_115.Device.block_ram_blocks : int)
        ~jtag_idcode:(sprintf "0x%08X" De2_115.Device.jtag_idcode : string)];
  ...
```

Also worth printing:

- the clocks with their ports and periods
- the clock fields a design can drive
- the pin groups with counts and the I/O standards they use
- the device's optional features and configuration image
- a PLL solved against the board's oscillator with its `intended_device_family` parameter features and configuration image

### The peripherals driven through the simulator

`Board.Sim.Physical.peripheral_outputs` reads a peripheral's output ports and `peripheral_inputs` drives its inputs:

```ocaml
let sim =
  Board.Sim.create_simple (fun (i : Signal.t Board.I.t) ->
    { Board.empty_output with
      peripherals = { green_leds = { leds = Signal.select i.switches 8 0 } }
    })
in
Board.Sim.release_reset sim;
Board.Sim.set_switches sim 0b10_0110_1001;
Board.Sim.cycles sim 1;
let green = !((Board.Sim.Physical.peripheral_outputs sim).green_leds.leds) in
printf "LEDG %s\n" (Bits.to_bstr green);
[%expect {| LEDG 001101001 |}]
```

### Negative controls for anything new

The DE2-115 file builds a board that wrongly claims decimal points and shows the conformance check complains:

```ocaml
module With_imaginary_decimal_points = Quartzite.Board.Make (struct
    include De2_115

    let seven_segment_decimal_point = true
  end)

let%expect_test "a board claiming decimal points its pins lack is caught" =
  Board_tests.check_ports_match_pins (module With_imaginary_decimal_points);
  [%expect
    {|
    ("Port width does not match its pin count" (board DE2-115) (port hex0)
     (rtl_width 8) (assigned_pins 7))
    ...
    |}]
;;
```

And the board drawn, which is the quickest review of widths and polarity:

```
SW    ▲▼▼▼▼▼▼▲▲▼▲▼▼▲▲▼▲▲      LEDR  ●○○○○○○●●○●○○●●○●●
KEY   [*] [ ] [ ] [ ]         HEX   [ ][ ][ ][ ][ ][ ][ ][ ]
```

## The command line tests

In `test/test_cli.ml`, add the entry and extend two tests:

```ocaml
let de2_115 : Board_entry.t =
  { id = "de2_115"
  ; library = "quartzite.de2_115"
  ; module_path = "Quartzite_de2_115.De2_115"
  ; board = (module Quartzite_de2_115.De2_115)
  }
;;

let boards = [ de10_lite; de2_115 ]
```

- `"boards"`: print `Board_info.summary` for yours
- `"boards on the JTAG chain, found by IDCODE"`: add the IDCODE jtagconfig reports for your board and check it finds your board's `id`.

## Commands to run:

```bash
dune build
dune runtest            # read every diff carefully before promoting
dune promote
dune build @fmt --auto-promote
dune build @doc         # the only part that checks the markup in doc comments is formatted correctly
```
