# FAQ

If you have additional questions that aren't answered below, just make a GitHub issue.

### Do I need Quartus to try it?

No. Writing a design, generating Verilog/Quartus project, simulating it and running its tests need only OCaml and opam. Quartus is needed to compile a design and program a board. See [Installation](installation.md).

### Do I need a board?
Not to start. Everything up to the compile works without one, and the board simulator emulates the same top level module that Quartus would compile. See [Testing](testing.md).

### Which Quartus version(s) is/are supported?
Quartus Prime Lite 18.1 is the version most tested / used in development. Lite is free and covers the FPGAs on the supported boards. Other versions are very likely to work as Quartus' API has not changed much over the years, however they are not all tested/verified. If you use a different version and find it doesn't work, please create a GitHub issue about it, providing as much detail as possible. If you find it does work, similarly make a GitHub issue and we can work to add it to a list of verified supported Quartus versions.

### Which operating systems do I need?
Linux and WSL 2 with a Windows install of Quartus have both been extensively tested. Native Windows and WSL 1 have not been tested. MacOS on Apple Silicon does not support Quartus and is not supported. See [Installation](installation.md#which-operating-system).

### Does it support my board?
[The board list](../boards/README.md) has every currently supported board. A board with an Intel / Altera FPGA can be added. See [Adding a device or a board](../contributing/porting/README.md).

### Does it support Xilinx, Lattice or other FPGAs?
No. quartzite is for Intel and Altera FPGAs and the Quartus toolchain only.

### Can I use Verilog or VHDL I already have?
Yes. `External_rtl` instantiates a module from a Verilog or VHDL file, or vendor IP from a `.qip`, and adds the files to the Quartus project. See [Existing RTL](../guides/existing-rtl.md).

### Can I edit the generated `.qsf` or Verilog?
Not really. Nothing is stopping you, but they are regenerated on every build. Pin assignments come from the board definition, timing constraints / assignments come from `Build_inputs`, and compile settings comes from `Compile_settings`. See [The Quartus project](../reference/quartus-project.md).

### Can I use Platform Designer or Nios II?
Not yet. quartzite already uses Platform Designer internally, to generate the JTAG IP behind `Jtag_master` and `Jtag_uart`, but a design cannot describe a system of its own, and there is no support for a Nios II processor. Both are planned though.

### Can a design talk to my computer?
Yes, over the JTAG cable used to program it: a byte console, probes on internal signals, and register reads and writes from OCaml. See [Host communication](../guides/host-communication.md).

### Is it stable?
No, not even a little. It's currently pre-alpha. The API is planend to change somewhat. For now if you want to use this I recommend pinning a specific commit/tag. [Status](../status.md) has what works, and will be expanded soon.

### Can you add support for Board/Chip XYZ?
Maybe. The boards aren't cheap and I don't have many of them. DE10-lite and DE2-115 are the only two supported boards, but the DE2 and DE1-SoC are both planned. If you are interested and have a board that isn't currently supported, please work on adding support for it! All contributions are welcome (provided they are well-tested!).

### Can I fork this / Extend it / Use if for XYZ?
Sure. The project has an MIT license but I don't have the time or desire to enforce it. Do whatever you want. I'd prefer if you want to extend or add features, they be contributed back to this repo, but I can't and won't stop you from doing otherwise.
