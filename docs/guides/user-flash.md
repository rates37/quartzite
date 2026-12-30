# The user flash

## What it is

The MAX 10 has flash memory on the die that a design can read, write and erase while it runs. Its contents survive a power cycle. It is separate from the flash that holds the FPGA's configuration, but `quartzite flash` erases both. It is driven through Intel's On-Chip Flash IP.

The user flash belongs to the FPGA chip itself, not to the board (i.e., it's not external to the chip), so it is a device feature: `Device.Ufm` (if the device has one).

Some things to note:

- Erase before writing a word again: An erase sets every bit to 1, and a write can only turn a 1 into a 0. Writing a word twice without an erase between leaves the AND of the two values. The write reports a failure if a bit had to go from 0 to 1.
- An erase covers a whole sector. On the 10M50 that's 8192 32-bit words per sector.
- Erasing wears it out: Intel rates the MAX 10's flash for 10,000 erase / program cycles.

## Which boards support it

| Board                               | Device  | Size                                                    |
| ----------------------------------- | ------- | ------------------------------------------------------- |
| [DE10-Lite](../boards/de10-lite.md) | 10M50DA | 64 KB: 16,384 words of 32 bits, in two sectors of 32 KB |

## The smallest design

This reads word 0 at power-up and shows its low 16 bits. KEY0 writes the switches there, and KEY1 erases the sector:

```ocaml
module De10_lite = Quartzite_de10_lite.De10_lite
module Board = Design.Make (De10_lite)
module Ufm = De10_lite.Device.Ufm
open Board

let create scope (i : Signal.t I.t) =
  let domain = primary_domain i in
  let spec = Domain.reg_spec domain in
  let pressed key = Utilities.With_domain.key_pressed ~domain i.buttons.:(key) in
  (* High until the first read is taken. *)
  let ready = wire 1 in
  let read = ~:(reg spec ~enable:ready vdd) in
  let flash =
    Ufm.create
      scope
      ~device:De10_lite.device
      ~domain
      { Ufm.I.address = zero Ufm.address_bits
      ; read
      ; write = pressed 0
      ; writedata = uresize i.switches Ufm.data_bits
      ; erase = pressed 1
      ; erase_sector = zero Ufm.erase_sector_bits
      }
  in
  ready <== flash.ready;
  let word = reg spec ~enable:flash.readdata_valid flash.readdata in
  { empty_output with
    seven_segment =
      Displays.of_alist
        (module Signal)
        ~count:num_seven_segment
        [ 0, Seven_segment.display_hex ~digits:4 (sel_bottom word 16) ]
  }
```

The design takes a `Scope.t`, so it uses `main`, not `main_simple`.

- A request is taken on a cycle with `ready` high and `read`, `write` or `erase` high. A request while `ready` is low is ignored
- `address` is a word address. Sector 0 is words 0 to 8191, and sector 1 is 8192 to 16383. `Ufm.sector_bits` contains their sizes
- `readdata_valid` is high for one cycle with each read's word. An erased word will read as `0xFFFFFFFF`.
- `finished` is high for one cycle at the end of each write and erase with `failed` if it did not work

At 50 MHz on a DE10-Lite, a read takes 19 cycles, a write 95 us, and an erase 2.3 ms. Intel gives maximums of 305 us and 350 ms. Wait for `finished` instead of counting clock cycles.

## Simulating it

In a flattened scope, such as `Board_sim`'s, the flash is a model with the same rules (writes clear bits, a write that would set a bit fails, and an erase covers the sector). Its contents survive a reset, so `Sim.reset` stands in for a power cycle. `~contents` gives it words to start with, as addresses and values. Every other word starts erased:

```ocaml
Ufm.create ~contents:[ 0, 0xCAFE; 1, 7 ] scope ~device ~domain request
```

The model's erase takes one cycle per word of the sector, and its write takes 64 cycles. Both are shorter than on the real board.

## Compiling it

`create` adds `user_flash.qsys` to the project, which Quartus generates during synthesis. It also sets `INTERNAL_FLASH_UPDATE_MODE` to `SINGLE IMAGE WITH ERAM`, the mode a design with a ROM needs on a MAX 10 so the two can be used together.

Combine `Ufm.message_policy` into the design's policy. It allows this warning:

| Code  | Why                                                       |
| ----- | --------------------------------------------------------- |
| 10036 | an object assigned and never read in the IP's own Verilog |

The report lists one unconstrained clock. It is `flash_se_neg_reg` inside the IP, a strobe to the flash block that Quartus counts as a clock.

## Advanced / Misc 

A design has one user flash, so it can have one `Ufm.create`.

Clearing the domain, or losing power, during a write or an erase leaves the words it was changing undefined.

The configuration flash cannot be reached. It doesn't have an address and the Flash IP refuses to write/erase it.

The flash can also erase a single page of 8 KB. `create` does not support it currently.
