# Using existing Verilog, VHDL and vendor IP

A design does not have to be all Hardcaml. `External_rtl` wires things like vendor IP, external verilog, etc. into a design and into the Quartus project from a single declaration.

Two things have to happen for an instance to compile, and doing one without the other is the usual failure:

- the generated Verilog instantiates the module
- the `.qsf` names the file the module is in

---

## Contents

1. [Including a plain .v file](#1-a-plain-v-file)
2. [Simulation](#2-simulation)
3. [Parameters and instance names](#3-parameters-and-instance-names)
4. [A .qip from the IP catalogue](#4-a-qip-from-the-ip-catalogue)
5. [Where the files go, and the WSL rule](#5-where-the-files-go)
6. [VHDL and SystemVerilog](#6-vhdl-and-systemverilog)
7. [What this does not do](#7-what-this-does-not-do)
8. [An IP in the pin wrapper](#8-an-ip-in-the-pin-wrapper)

---

## 1. A plain .v file

`examples/de10_lite/popcount/` demonstrates this process. The Verilog in a separate `.v` file:

```verilog
// popcount.v
module popcount #(
    parameter WIDTH = 10
) (
    input  wire [WIDTH-1:0] data,
    output reg  [3:0]       count
);
  ...
endmodule
```

Then the design declares the module's ports as Hardcaml interfaces, with the same spellings and at the widths the file uses, and applies the functor:

```ocaml
module Ports = struct
  module I = struct
    type 'a t = { data : 'a [@bits num_switches] } [@@deriving hardcaml]
  end

  module O = struct
    type 'a t = { count : 'a [@bits 4] } [@@deriving hardcaml]
  end
end

module Verilog_popcount = External_rtl.Make (struct
    let entity = "popcount"
    let sources = [ External_rtl.Source.file "examples/de10_lite/popcount/popcount.v" ]

    module I = Ports.I
    module O = Ports.O
  end)
```

`create` then reads like any other block:

```ocaml
let create scope (i : Signal.t I.t) =
  let { Ports.O.count } =
    Verilog_popcount.create
      ~instance:"switch_popcount"
      ~parameters:[ Parameter.create ~name:"WIDTH" ~value:(Int num_switches) ]
      ~simulation_model:count_ones
      scope
      { Ports.I.data = i.switches }
  in
  ...
```

`-emit-project` copies the file in:

```
$ dune exec examples/de10_lite/popcount/main.exe -- \
    -project popcount -emit-project examples/de10_lite/popcount/build
emitted popcount into examples/de10_lite/popcount/build:
  de10_lite_top.v
  popcount.qsf
  popcount.sdc
  popcount.qpf
  popcount.v

$ grep VERILOG_FILE examples/de10_lite/popcount/build/popcount.qsf
set_global_assignment -name VERILOG_FILE de10_lite_top.v
set_global_assignment -name VERILOG_FILE popcount.v
```

**Note**: Nothing checks `Ports.I` and `Ports.O` against the file. If a port is named or sized wrongly, it is identified as an analyser error naming the port (i.e., during Quartus' compile, not the quartzite one), so take extra care in ensuring names are aligned correctly.

The path in `sources` is resolved when the program runs, not when it is compiled. An absolute path always works. A relative one is relative to the working directory of whatever emits the project.

## 2. Simulation

Cyclesim can't model a module it only has Verilog for. Without help, a design holding one cannot be simulated at all.

`~simulation_model` can be used here. `Board_sim` builds a flattening scope, and in a flattening scope `create` calls the model instead of instantiating:

```ocaml
let count_ones (i : Signal.t Ports.I.t) =
  { Ports.O.count = uresize (popcount i.data) 4 }
;;
```

Without one, attempting to simulate raises:

```
("This external RTL module has no simulation model" (entity popcount)
 (hint
  "Cyclesim cannot read the source file, so pass [~simulation_model] to describe the
   module in Hardcaml, or build the design in a scope that does not flatten"))
```

## 3. Parameters and instance names

`~parameters` are the module's parameters or generics, as `Parameter.Int`, `String` or `Real`. Quartus reports what it applied, in the synthesis report's parameter panel:

```
; Parameter Settings for User Entity Instance: popcount:switch_popcount ;
+----------------+-------+----------------------------------------------+
; Parameter Name ; Value ; Type                                         ;
; WIDTH          ; 10    ; Signed Integer                               ;
```

`~instance` names the instance in the generated Verilog. Fitter messages, the hierarchy in the fit report and any instance assignment in the `.qsf` refer to that name.

## 4. A .qip from the IP catalogue

Generated IP is provided as a `.qip`, which lists the files that make it up. To include a `.qip`, give the `.qip` file and each of the files it lists:

```ocaml
module Fifo = External_rtl.Make (struct
    let entity = "dcfifo_wrapper"

    let sources =
      [ External_rtl.Source.file "ip/dcfifo/dcfifo_wrapper.qip" ~name:"ip/dcfifo_wrapper.qip"
      ; External_rtl.Source.copy_only "ip/dcfifo/dcfifo_wrapper.v" ~name:"ip/dcfifo_wrapper.v"
      ]
    ...
  end)
```

`Source.file` names the `.qip` in the `.qsf`, as `QIP_FILE`, and copies it in. `Source.copy_only` copies a file without naming it, which is right for the files the `.qip` already lists: naming one as a source as well compiles its entity twice.

The `.qip` refers to its files by paths relative to itself, so the copies have to keep the layout the `.qip` expects. `~name` is where each lands relative to the project directory, and the example above flattens `ip/dcfifo/` into `ip/`, which works because the two stay together relative to one another. Where the layout is more than one directory deep, either preserve it with `~name` or leave the tree where it is and add it with `Source.directory`, which is a `SEARCH_PATH` assignment:

```ocaml
External_rtl.Source.directory "/mnt/c/ip/ddr3"
```

The `.qsf` names the directory by a path relative to the project directory, so a Windows Quartus driven from WSL and a Linux Quartus both resolve it. A directory on a different Windows drive from the project (`/mnt/d/...` for a project under `/mnt/c/`) has no relative path, and emitting the project raises. Copy the files in with `Source.copy_only` instead.

A `.qip` from Platform Designer also lists files above its own directory, such as `../../system.sopcinfo`. Leave one out and the compile still succeeds, with Warning (12914) saying the `.sopcinfo` is not embedded in the `.sof`. System Console reads that file, so copy it in, at the same place relative to the `.qip`, if you use System Console with the system.

The PLL is worth noting: quartzite instantiates `altpll` directly, with parameters solved in OCaml, so a derived clock doesn't need a separate `.qip` file, contrary to how a Quartus user might expect. See [Deriving a clock](clocks-and-plls.md#deriving-a-clock).

## 5. Where the files go

Every source ends up as a file in the project directory, beside the `.qsf`.

That is because of how this gets driven under WSL. In the supported WSL setup, Quartus is a Windows install, and a Windows executable cannot open `/home/you/rtl/uart.v`: the fitter resolves the paths in the `.qsf`, and it resolves them as Windows paths. A path that works for `dune build` is not necessarily one that the fitter can read.

So on WSL:

- a source anywhere on disk is fine, because it is copied
- a `Source.directory` is not copied, so it must be under `/mnt/` for a Windows Quartus to reach it, on the same drive as the project
- the project directory itself must be under `/mnt/`, which was already a precondition

A path that does not resolve is an error at emit time:

```
("Cannot read a file the design contributes to the project" (file rtl/not_here.v)
 (working_directory /home/you/project)
 (error "rtl/not_here.v: No such file or directory")
 (hint
  "the path is resolved when this program runs, so give an absolute one or run from the
   directory it is relative to"))
```

The error is raised before Quartus starts. Without the check, Quartus would stop partway through the compile with `Error (12006)`, and this would take significantly longer to surface.

## 6. VHDL and SystemVerilog

The file extension automatically picks the assignment: `.v` is `VERILOG_FILE`, `.sv` is `SYSTEMVERILOG_FILE`, `.vhd` and `.vhdl` are `VHDL_FILE`, `.qip` is `QIP_FILE`, `.qsys` is `QSYS_FILE`, and `.mif`, `.hex` and `.sdc` are `MIF_FILE`, `HEX_FILE` and `SDC_FILE`. An extension not in that list raises. For anything else, contribute the assignment yourself with `Build_inputs.global_assignment` and the file with `Build_inputs.file_to_copy`.

Mixing languages is a Quartus responsibility. Quartus Prime Lite can read both VHDL and Verilog in the same project.

A Verilog header is not a source and does not get an assignment. Put its directory in a `Source.directory`.

## 7. What this does not do

- No `inout` support: Hardcaml's `Signal` and `Circuit` model no bidirectional port, so a module with one cannot be instantiated through an interface. A module whose `inout` goes to the board's pins can sit in the pin wrapper instead: see section 8
- No IP **generation**: quartzite does not run `qsys-generate` or the IP catalogue. Bring your own generated output artifacts
- No timing constraints of the module's own: IP that needs a `set_false_path` or a `create_generated_clock` needs it contributed alongside, through `Build_inputs.sdc`. A `.qip` that carries its own `.sdc` handles itself
- No port checking: As mentioned above the interface is a claim about the file that only the Quartus analyser checks

## 8. An IP in the pin wrapper

Some vendor IP drives the board's pins itself through an `inout`, e.g., Intel's SDRAM controller on the data bus. A Hardcaml design has no `inout` port, so such a module cannot sit inside it. It can sit in the generated pin wrapper, where the `inout` can reach the pins directly. Two things are needed for it:

- `Core_port`: adds ports to the design's top level beyond the board's. While the design elaborates, `Core_port.output name signal` adds an output and `Core_port.input name width` adds an input and returns its signal. These carry the signals between the design and the module. Any other port beyond the board's is an error.
- `Wrapper_instance`: describes the module for the wrapper: its name, its instance name, and what each of its ports connects to: a group of the board's pins, by its port name in the pin table, as an output or an `inout`, or one of the design's `Core_port`s. A design contributes it with `Build_inputs.wrapper_instance`.

The wrapper then declares each pin group the instance takes as a whole port, connects it to the instance, and leaves the design's own port for those pins unconnected. The board's peripheral for those pins does nothing, and its input reads 0. The design's added ports become wires between the design and the instance.

`Sdram.Intel` in `src/drivers/sdram.ml` is an example. It contributes a generated `.qsys` (section 4's `External_rtl.Source.generated`), the `Wrapper_instance`, and the Avalon signals as `Core_port`s:

```ocaml
{ Wrapper_instance.module_name = "sdram_controller"
; instance_name = "sdram_ip"
; ports =
    [ "clk_clk", Core "sdram_ip_clk"
    ; "s1_address", Core "sdram_ip_address"
    ; (* ... *)
      "wire_addr", Pins_output "dram_addr"
    ; "wire_dq", Pins_inout "dram_dq"
    ; (* ... *)
    ]
}
```

Cyclesim cannot run the module, and the board simulator does not build the wrapper. In a flattened scope a design can give something in its place, as `Sdram.Intel.create` gives the native controller.
