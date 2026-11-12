# SRAM

## Description

Asynchronous static RAM: memory outside the FPGA with no clock pin. `Quartzite_drivers.Sram` is a controller for it, with a model of the chip for simulation.

SRAM is the simplest external memory to use:

- No clock leaves the FPGA (no PLL and no clock to constrain)
- No refresh and no start-up sequence (the memory is ready at power-up)
- Every access takes the same time (approx 4 cycles at 50 MHz, i.e., about 25 MB/s)

It is usually much smaller than the board's [SDRAM](sdram.md).

## Which boards have it:

| Board                           | Part                        | Size                           |
| ------------------------------- | --------------------------- | ------------------------------ |
| [DE2-115](../boards/de2-115.md) | ISSI IS61WV102416BLL, 10 ns | 2 MB: one million 16-bit words |

## Example:

```ocaml
module Board = Design.Make (Quartzite_de2_115.De2_115)
module Sram = Quartzite_de2_115.Peripherals.Sram
open Board

let create (i : Signal.t I.t) =
  let request = { Sram.Request.valid; write; address; writedata; byteenable } in
  let response, pins = Sram.create (primary_domain i) request ~dq:i.peripherals.sram in
  (* ... use response.readdata, response.readdatavalid, response.ready ... *)
  empty_output |> O.update_peripherals ~f:(fun p -> { p with sram = pins })
;;
```

The request and response are the same shape as `Sdram`'s:

- A request is taken on a cycle where `valid` and `ready` are both high
- `address` is a word address, 20 bits
- `writedata` is 16 bits, with a 2-bit `byteenable`: bit 0 is the low byte
- Each read answers with one cycle of `readdatavalid`

A design written against one memory should move to the other with the module name and the widths changed.

`create` takes any clock domain (in this snippet it's given the board's 50 MHz). The cycles each access takes come from the chip's timing and that clock's frequency. At 50 MHz, a read holds OE low for 2 cycles and a write holds WE low for 1. A faster clock gets more cycles per access, up to about 83 MHz. Above that, the clock's period is shorter than the 12 ns each pin path is allowed, which no number of cycles fixes, so `create` raises.

`examples/de2_115/sram_test` walks the whole memory with a pattern, for as long as the board runs and latches LEDR1 on if a word reads back wrong.

## Simulation:

`Sram.Model` is the chip:

```ocaml
let sim = Sim.create_simple create in
let chip = Sram.Model.create ~clock_hz:50_000_000 () in
Sim.attach sim (fun o i -> Sram.Model.model chip o.sram i.sram);
```

It stores what is written and raises when the pins do something the chip does not allow, e.g.,:

- the chip and the FPGA both driving the data pins at once
- the FPGA driving the data pins before the chip's outputs have released after OE rises (tHZOE)
- WE low for less than the datasheet's pulse width
- the address or the data changing while WE is low
- the address or the data set up for less than tAW or tSD before WE rises

Before the address has been steady for the access time, a read gives a placeholder value derived from the address. Once OE rises, the pins carry the complement of the last word driven.

## Compiling it

The chip doesn't have a clock, so `create` bounds each pin path in nanoseconds, with `set_max_delay` and `set_min_delay`:

- from the controller's registers to the pins
- from the data pins back to the capture register

The budgets leave the chip's access and pulse times inside the cycles the controller allows. Quartus counts the ports as constrained, so `-meets-timing` checks them. Every register on a pin is placed in the pin's I/O cell.

Every design on a board with SRAM has the SRAM pins (tied off when unused), so a message policy's 13410 rule mentions them. `sram_ce_n` is low in a design that uses the SRAM, which 13410 also reports.

## Misc:

### What the controller does

Each access starts with a cycle in which neither the chip nor the FPGA drives the data pins and only the address is set. Then:

- for a read: takes OE low and captures the data at the end of the last OE cycle
- for a write: drives the data and takes WE low, then raises WE and holds the data for one more cycle

The rule that nobody drives in the first cycle keeps the chip and the FPGA from driving the data pins at the exact same moment, which the chip's datasheet warns against.

The chip-enable pin is held low, since there is one chip. OE and WE start high from the moment the FPGA is configured, so the chip doesn't receive a write while the design is in reset

### Another chip

`Sram.Model.create ~chip` takes another chip's timing, so a test can check that a controller that is fine for one chip breaks the rules of a slower one. `Sram.Make` takes the address width, the chip's timing as a `Sram.Chip.t`, and the pins, for a board with a different part.
