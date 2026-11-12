# SDRAM

## Description

Synchronous DRAM: tens of megabytes outside the FPGA, with a clock pin and a refresh rate that the controller must keep up. `Quartzite_drivers.Sdram` is a controller written in Hardcaml, with a model of the chip, so a design that uses the memory can run in simulation before it reaches the board. Note: some boards also have [SRAM](sram.md).

## Which boards include it:

| Board                               | Size   | Data width | Parts                              |
| ----------------------------------- | ------ | ---------- | ---------------------------------- |
| [DE10-Lite](../boards/de10-lite.md) | 64 MB  | 16 bits    | one ISSI IS42S16320D               |
| [DE2-115](../boards/de2-115.md)     | 128 MB | 32 bits    | two of the 16-bit chips on one bus |

## Example design

```ocaml
module Board = Design.Make (Quartzite_de10_lite.De10_lite)
module Sdram = Quartzite_de10_lite.Peripherals.Sdram
open Board

let create scope (i : Signal.t I.t) =
  let clocks =
    Quartzite_drivers.Sdram.Clock.create
      (module Device.Pll)
      scope
      ~reference:(primary_domain i)
  in
  let domain = Quartzite_drivers.Sdram.Clock.domain clocks in
  let request = { Sdram.Request.valid; write; address; writedata; byteenable } in
  let response, pins = Sdram.create clocks request ~dq:i.peripherals.sdram in
  (* ... use response.readdata, response.readdatavalid, response.ready ... *)
  empty_output |> O.update_peripherals ~f:(fun p -> { p with sdram = pins })
;;
```

### The clocks

`Clock.create` makes two 100 MHz clocks from the PLL:

- one for the controller: `Clock.domain clocks` is its domain, which the logic that makes requests runs in
- one for the chip's clock pin: 3 ns earlier, to make up for the delay on the SDRAM's clock pin

The controller's domain is held in reset until the PLL locks.

### Requests

A request is taken on a cycle where `request.valid` and `response.ready` are both high:

| Field        | Width on the DE10-Lite (DE2-115) |                                           |
| ------------ | -------------------------------- | ----------------------------------------- |
| `valid`      | 1                                |                                           |
| `write`      | 1                                | 1 to write, 0 to read                     |
| `address`    | 25 (25)                          | a word address: 32M words of 16 (32) bits |
| `writedata`  | 16 (32)                          |                                           |
| `byteenable` | 2 (4)                            | one bit per byte. Reads ignore it         |

### The Repsonse

Reads answer in the order they were taken, each as one cycle of `readdatavalid` with the data on `readdata`. `ready` is low while an access, a refresh or the start-up sequence is running. After reset, start-up takes about 200 µs, and `ready` stays low until it finishes.

A request is a plain handshake, so the simplest user holds `valid` high and steps on to the next address each cycle `ready` is high. `sdram_test` does exactly that:

```ocaml
( Writing
, [ valid <-- vdd
  ; write <-- vdd
  ; when_ response.ready [ address <-- address.value +:. 1 ]
  ] )
```

### Crossing to the controller's clock

The controller runs at 100 MHz and the board's oscillator at 50 MHz, and the two clocks are kept apart in timing analysis. Logic that makes requests should run on `Clock.domain`. A single bit from the 50 MHz side, such as a switch, needs a synchronizer.

`examples/<board>/sdram_test` walks the whole memory with a pattern, for as long as the board runs. LEDR0 toggles at the end of each pass, LEDR1 latches on if a word reads back wrong, and the last LED lights once the PLL has locked.

## Simulating it

`Sdram.Model` is the chip. Attach it to the board simulator:

```ocaml
let sim = Sim.create create in
let chip = Sdram.Model.create ~clock_hz:100_000_000 () in
Sim.attach sim (fun o i -> Sdram.Model.model chip o.sdram i.sdram);
Sim.release_reset sim;
```

The model stores what is written and returns it after the CAS latency. It also checks every command against the chip, and raises with the rule and the cycle when one breaks:

```
("The SDRAM model saw a command the chip does not allow" (rule tRCD)
  (cycle 20058) (details ((cycles 2) (needs 3))))
```

It checks:

- the start-up sequence and the time before the first command
- every gap the datasheet sets: tRCD, tRP, tRAS, tRC, tWR and tMRD
- that a row is open before a read or write, and closed before a refresh
- the mode register
- that each command is one the controller sends, so a stray BURST TERMINATE raises
- that the FPGA is not driving the data pins in the cycle the chip drives read data
- the refresh rate: once 9 average refresh periods pass with no refresh, the model raises on that cycle, since the chip allows 8 to be postponed. A controller that stops refreshing fails at that point

A word that has not yet been written reads as a value made from its address (rather than junk), so a design that reads before writing gets an obviously wrong value and simulations can deterministically check for this. A read's data is on the pins for one cycle only. Every other cycle the pins carry the complement of the last word driven, so a controller that captures a cycle early or late can be identified.

A walk of the whole 64 MB is too long to simulate. The board simulator runs a few thousand cycles a second, and a full walk is about 500 million cycles. `sdram_test` takes `~words` to walk only the start of the memory in a test. `test/test_sdram.ml` walks every word of a 512-word chip made with the same controller.

In simulation both clocks are the simulation's clock, and the model counts cycles as controller cycles at the `clock_hz` it is given.

## Compiling it

`Sdram.create` adds the relevant constraints:

- `dram_clk` as a clock of its own, generated from the PLL output that drives it
- output delays on the address, command, byte mask and data pins, from the chip's setup and hold times
- input delays on the data pins, from its access and output hold times
- a multicycle exception on reads, which are captured one cycle later than the timing analyser would assume
- every pin register placed in the pin's I/O cell

On the DE10-Lite, reads have 2.8 ns of setup and 1.2 ns of hold to spare at the worst corners, and writes and commands 3.5 ns and 2.4 ns. On the DE2-115, reads have 2.8 ns and 1.5 ns, and writes and commands 2.6 ns and 3.2 ns.

Combine `Quartzite_drivers.Sdram.message_policy` into the design's policy. It allows 15064: the chip's clock reaches its pin through ordinary routing, which the timing analysis already accounts for. Every design on either board has the SDRAM pins tied off when unused, so their 13410 rule mentions them.

## Advanced / Misc:

### What the controller does:

Each access is ACTIVE (open the row), then READ or WRITE, then PRECHARGE (close the row), with each gap counted in cycles from the chip's datasheet. No row stays open between accesses. One access every 8 cycles or so, about 25 MB/s.

The chip loses its contents unless every row is refreshed every 64 ms. The controller refreshes one row every 7.4 µs, between accesses, so `ready` drops briefly that often.

At start-up, the controller waits 200 µs and precharges every bank. It then sends 8 refreshes and sets the mode register (CAS latency 3, one word per access), as per the datasheet.

The chip select is held low throughout: there is only one chip so every command selects it.

### Using Intel's controller instead

`Sdram.Intel.create` is the same controller from Intel, `altera_avalon_new_sdram_controller`, which Platform Designer generates during the compile. It takes the same request and gives the same response, so a design swaps by changing one call:

```ocaml
let response, pins = Sdram.create clocks request ~dq:i.peripherals.sdram in
(* becomes *)
let response, pins =
  Sdram.Intel.create
    ~family:Device.family
    ~device
    scope
    clocks
    request
    ~dq:i.peripherals.sdram
in
```

`device` is the board's full ordering code, which `Design.Make` brings into scope. `sdram_test` builds both: `make compile` for the native controller, and `make compile BACKEND=intel` for Intel's, into `build-intel`.

The IP's parameters come from the same `Sdram.Chip.t`, so it refreshes at the chip's rate.

### Intel Controller Quirks

Intel's controller drives the data pins through an `inout`, which a Hardcaml design cannot have. So the IP sits in the generated pin wrapper beside the design. The request crosses to it through ports the design adds to the top level, and the wrapper connects the SDRAM pins, to the IP. The general mechanism is explained in [Existing RTL](existing-rtl.md#8-an-ip-in-the-pin-wrapper).

### Simulation

Cyclesim cannot run the IP. In the board simulator, `Sdram.Intel.create` builds the native controller, so the same test runs against `Sdram.Model`. A simulation cannot tell the two apart.

### Compiling

The constraints are the same as the native controller's. Reads still meet timing with 1.9 ns of setup and 1.5 ns of hold at the worst corners, a little less than the native controller's. Combine `Sdram.Intel.message_policy`, from the board's `Peripherals.Sdram`, into the design's policy, beside `Quartzite_drivers.Sdram.message_policy`.

### Another board or chip

`Sdram.Make` takes the geometry and the chip:

```ocaml
module Sdram = Quartzite_drivers.Sdram.Make (struct
    let data_bits = 16
    let row_bits = 13
    let column_bits = 10
    let bank_bits = 2
    let chips = 1
    let cas_latency = 3
    let chip = Quartzite_drivers.Sdram.Chip.is42s16320d_7
    let pins = Pins.sdram
  end)
```

`chips` is the number of chips side by side on one bus. The DE2-115 applies it with `data_bits = 32` and `chips = 2`: two 16-bit chips on a 32-bit bus, sharing the address and command pins. `Sdram.Chip.t` holds the datasheet's timing in nanoseconds.
