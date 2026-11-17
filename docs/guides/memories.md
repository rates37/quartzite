# Memories

## Memories

`Memory` is `Ram_style.block` applied for you, plus a capacity check for the part/size your board carries. It comes out of `Design.Make` already applied to that part:

```ocaml
let stored =
  Memory.single_port
    ~name:"scratchpad"
    ~clock:i.clock
    ~address
    ~write_enable:write
    ~write_data:(sel_bottom i.switches 9)
    ~depth:1024
    ()
;;
```

That is a 9216-bit M9K for the DE10-lite. `simple_dual_port` is the same with separate read and write addresses, and `?style:`Logic` refuses the block RAM for a memory of a few words. Every read costs one cycle.

A memory larger than the part raises where it is built, not in the Quartus fitter stage multiple minutes (or longer) later:

```
("The memory is larger than the block RAM on this device" (device 10M50)
 (family "MAX 10") (width 12) (depth 307200) (requested_bits 3686400)
 (available_bits 1677312) (blocks_needed 450) (blocks_available 182) (block M9K)
 (hint "make it smaller, put it off-chip, or build it for a part with more block RAM"))
```

Memories that each individually fit can still exceed the part's capacity together. Each block memory and each ROM records its block count, and emitting the project or creating a `Sim` checks the sum. For example, two 8 by 131,072 memories on the DE10-Lite raise:

```
("The design's memories do not fit the block RAM on this device"
 (device 10M50) (blocks_needed 256) (blocks_available 182)
 (memories
  (((name framebuffer) (width 8) (depth 131072) (blocks 128))
   ((name bg_layer) (width 8) (depth 131072) (blocks 128))))
 (hint "shrink the largest, lower a framebuffer's bpp, or move one off-chip"))
```

The count is a lower bound. A design that is a block or two under the limit can pass this check and still fail the fitter. Block RAM inside vendor IP, such as the JTAG UART's FIFOs, is not counted. `Build_inputs.block_ram_blocks_used` gives the total.

`rom` takes contents and writes them out as a `.mif`:

```ocaml
let glyph = Memory.rom ~name:"glyphs" scope ~contents ~clock:i.clock ~address
```

Quartus on MAX 10 doesn't infer initialised memory from Verilog, so this instantiates an `altsyncram` megafunction in ROM mode, contributes the `.mif`, its `MIF_FILE` assignment, and the configuration mode MAX 10 needs before memory contents reach its flash at all. Under a flattened scope, as the simulator builds, it is a multiplexer over the same contents instead.
