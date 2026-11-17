# The Quartus project

## Telling Quartus what to keep

Synthesis removes and merges registers, and often automatically picks how a memory or a multiplier is implemented. `Device.Attribute` is the set of Quartus attributes that can be used to override those decisions. Every value is a `Hardcaml.Rtl_attribute.t`, and `apply` attaches a list of them to a signal and gives the signal back:

```ocaml
module A = Quartzite_max10.Attribute

let synchronizer ~clock ~stages signal =
  let spec = Reg_spec.create ~clock () in
  let attributes = A.[ preserve true; dont_merge true ] in
  List.init stages ~f:Fn.id
  |> List.fold ~init:signal ~f:(fun signal _ -> A.apply attributes (reg spec signal))
;;
```

`preserve` and `dont_merge` keep a synchroniser two registers deep instead of them being merged into one. `Ram_style.block` asks for the family's block RAM, `Ram_style.logic` refuses it, `Fsm_encoding` sets the state encoding. Quartus applies it to the register it extracts as the state machine. A register loaded with a constant in each state, such as a registered output, can be extracted in place of the state register, and an encoding on the state register then has no effect. Check the "State Machine" table in the `.map.rpt` names the register you put the attribute on.

The attributes come out in the Verilog as `(* preserve=1 *)` on the declaration of the signal, so name signals with `--` to be able to read the result. Quartus ignores an attribute it does not recognise instead of reporting it. Every one of the supported attributes was manually compiled and checked against the fit report with Quartus 18.1 Lite, each attribute once with it and once without to confirm the attribute takes effect. `Rom_style` is the one you cannot use yet, because Quartus accepts the attribute, but inferring a ROM needs a memory with initial contents (not supported in Hardcaml). `Memory.rom` instantiates the vendor memory primitive for that reason.

## Adding to the Quartus project

A design sometimes needs something in the project files that is not provided by the quartzite boards, e.g., an extra Verilog source, a `.mif` next to the bitstream, generated IP, a timing constraint of its own, etc.. `Build_inputs.contribute` supports this:

```ocaml
let create (i : Signal.t I.t) =
  Build_inputs.contribute
    (Build_inputs.concat
       [ Build_inputs.generated_file ~name:"rom.mif" ~contents:mif
       ; Build_inputs.mif_file "rom.mif"
       ; Build_inputs.sdc [ Sdc.Derive_pll_clocks ]
       ]);
  { empty_output with leds = i.switches }
;;
```

`generated_file` is written into the project directory and `file_to_copy` copies one in from disk, the rest become `.qsf` and `.sdc` lines. Contributions combine, so two instances of one peripheral asking for the same `.qip` only give one line. Two of them disagreeing about the top-level entity is an error.

The same applies for a global assignment. Quartus keeps the last value it reads for an assignment name, so a design, the device and the board setting one name to two values would leave two of them with a setting that never reaches the fitter. In quartzite, this is an error naming the assignment and both values. Names that list files or search paths, such as `VERILOG_FILE` and `MIF_FILE`, take as many lines as they are given. The optimisation and fitter settings have typed names of their own, under [Compile settings](command-line.md#compile-settings).

`instance_assignment` says something about one node instead of about the project, and lands in its own block of the `.qsf` between the global assignments and the pin table:

```ocaml
Build_inputs.contribute
  (Build_inputs.concat
     [ Build_inputs.virtual_pin "data[31..0]"
     ; Build_inputs.instance_assignment
         ~name:"FAST_OUTPUT_REGISTER" ~value:"ON" ~to_:"vga_r[*]"
     ]);
```

```
set_instance_assignment -name VIRTUAL_PIN ON -to data[31..0]
set_instance_assignment -name FAST_OUTPUT_REGISTER ON -to vga_r[*]
```

A virtual pin is fitted to a LAB input rather than to a device pin, so a block with more ports than the board has pins compiles on its own and the fitter reports its real area and Fmax without a board-shaped wrapper around it.

## Timing constraints

`Sdc.t` is one constraint as data (rather than as a line of TCL), so the things that have to agree are checked in one place: a clock's name and its period come from the same `Clock.t`, and a test asserts a constraint is present by matching on it. A board contributes false paths for its switches, keys, LEDs and displays, and `Build_inputs.sdc` is how a design can add its own.

Beyond `Create_clock` and the two `false_path_*_pins` shorthands, the type covers what a peripheral with a clock on it needs:

| To say                                                            | Constructor                           |
| ----------------------------------------------------------------- | ------------------------------------- |
| a clock forwarded out of a pin, or divided down inside the design | `Create_generated_clock`              |
| the off-chip clock a source-synchronous input is measured against | `Create_virtual_clock`                |
| a second delay on a bus already constrained against another clock | `Input_delay { add_delay = true; _ }` |
| a path between two clock domains, or through one node             | `false_path ~from_ ~through ~to_`     |
| a bound in nanoseconds instead of clock cycles                    | `max_delay`, `min_delay`              |
| clocks that reach the same logic but never at once                | `Exclusive_clock_groups`              |

Each of `false_path`, `multicycle`, `max_delay` and `min_delay` takes `?from_`, `?to_` and `?through` as an `Sdc.Collection.t`: `Ports`, `Clocks`, `Registers`, `Keepers`, `Cells`, or `Raw` for a manually written TCL expression. `Registers` is `[all_registers]`; the other list forms are `get_ports`, `get_clocks`, `get_keepers` and `get_cells` over a brace-quoted pattern list. An omitted clause is an omitted TCL option.

`Sdc.sort` puts the file in the order it has to be read in: clock definitions first, a generated clock after `derive_pll_clocks`, `derive_clock_uncertainty` after both, then clock groups, I/O delays and exceptions. `Sdc.Raw` is still there for anything not covered, and sorts last because its contents are unknown.

Trying a constraint costs a timing analysis, not a compile. `make sta` re-emits the project's `.sdc` and re-runs `quartus_sta` over the already existing fit. See [Running one stage](command-line.md#running-one-stage).

## Pins a design does not use

The generated top level has a port for every pin of the board. quartzite writes a second Verilog module, `<board>_top_pads.v`, which is the project's actual `TOP_LEVEL_ENTITY` and has a port only for the pins the design uses:

- an input bit that no output depends on is omitted, along with its `.qsf` assignment and any `.sdc` line linked to it
- an output keeps its pin even when the design ties it to a constant / doesn't use it, so a blank display or an LED held off is driven to a known level (a floating segment can glow faintly)
- the primary clock is just an input like any other. A fully combinational design with no registers does not have a clock

A pin left off is a tri-stated input, which is what the `.qsf` makes every unused pin. A bus the design reads part of becomes one port per bit that it reads, so a design reading `SW0` alone has a port named `sw[0]` but not `sw[1] - sw[n]`. A simulation runs the top level inside this module, where every port is still there.

The search runs over the elaborated circuit, so an input that the design only reads through logic that doesn't reaches an output is left out as well. It works bit by bit through `select`, concatenation and the bitwise operations. Through anything else, such as an adder, every bit of the operand counts as used.

A design that names its own top-level entity with `Build_inputs.top_level_entity` gets no wrapper module and keeps every pin. Both supported boards have a GPIO header, whose pins need the module, so on them that raises.
