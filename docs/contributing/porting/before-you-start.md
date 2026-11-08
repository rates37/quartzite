# Before you start

## What you need

- Make sure the initial repository builds: `dune build` and `dune runtest` clean. See [Installation](../../user/installation.md)
- A Quartus install that supports your target device. The install will also provide the bank map, the block RAM count and the IDCODE, among other necessary info about your device
- The board's reference pin assignments. Intel ships them for many Terasic boards under `<quartus root>/../University_Program/Computer_Systems/<BOARD>/`. For example, an 18.1 install has DE0-CV, DE0-Nano, DE0-Nano-SoC, DE1-SoC, DE10-Lite, DE10-Nano, DE10-Standard and DE2-115. For other boards, the vendor's own "golden top" or system builder project will have the same information
- The board's user manual, for the configuration device, key and display polarity, and which clock inputs exist
- The board / device itself. A PR that hasn't been tested on a real board will not be merged until it has been

Under WSL with a Windows Quartus, keep Quartus projects under `/mnt/c/...`, as a Windows executable cannot open files on the WSL side.

Note: The paths in this document assume Quartus 18.1 Prime Lite. Actual paths may vary slightly based on your install platform and Quartus version.

## Gathering the facts

Collect these before implementing:

| Fact/Info                                 | Where to find it                                              | Where it goes                                 |
| ----------------------------------------- | ------------------------------------------------------------- | --------------------------------------------- |
| Family string                             | Quartus' device list, or a project the IDE created            | `Family.t`                                    |
| Ordering code, e.g., `EP4CE115F29C7`      | Board manual, the chip's marking, the reference `.qsf`        | board `device`                                |
| Part number, e.g., `EP4CE115`             | The start of the ordering code                                | `Part.t.name`                                 |
| Block RAM type                            | Family handbook                                               | `Device.block_ram`                            |
| Block RAM count                           | Fit report of any compile                                     | `Part.t.block_ram_blocks`                     |
| Logic elements, multiplier elements, PLLs | Part overview table, confirmed by a fit report's denominators | `Part.t`, reaching `Device.capacity`          |
| JTAG IDCODE                               | `quartus/bin64/pgm_parts.txt`, jtagconfig                     | `Part.t.jtag_idcode`                          |
| Bank of every pin                         | `.pin` file of any compile                                    | generated bank map                            |
| Configuration image                       | Board manual: on-die flash or EPCS/EPCQ                       | `Device.configuration_image`                  |
| Pin locations and I/O standards           | Vendor reference `.qsf`, through `quartzite import-qsf`       | `pins.ml`                                     |
| Clock inputs and frequencies              | Reference `.qsf` and `.sdc`, manual                           | `clocks.ml`                                   |
| Key and display polarity                  | Manual schematics                                             | `keys_active_low`, `seven_segment_active_low` |
| Digits with a decimal point               | Pin count per `HEX` port: 8 or 7                              | `seven_segment_decimal_point`                 |

### An empty Quartus project can provide:

Make a project in Quartus for the exact ordering code, with one trivial Verilog module (`assign LEDR = SW;` is enough), and compile it.

#### The block RAM count

This is the denominator of "Total memory bits" in the report `output_files/<project>.fit.rpt`, divided by the bits of one block:

```
; Total memory bits                  ; 0 / 3,981,312 ( 0 % )                       ;
```

3,981,312 / 9216 = 432 M9Ks for the EP4CE115. `Block_ram.bits` gives the block size: M9K is 9216, M10K is 10240.

#### The pin count

This is the denominator of "Total pins" in the same report. The bank map you generate should list exactly that many pins.

```
; Total pins                         ; 36 / 529 ( 7 % )                            ;
```

#### The `.pin` file

`output_files/<project>.pin`, lists every pin of the package, regardless if used or not, with its bank. It is the input to the bank map generator.

### The IDCODE

`quartus/bin64/pgm_parts.txt` has one line per part. The IDCODE is the first hexadecimal field. E.g.,:

```bash
grep "^EP4CE115F29 \|^10M50DAF484 " /mnt/c/intelFPGA_lite/18.1/quartus/bin64/pgm_parts.txt
```

```
10M50DAF484 717 14 61 5 484 zb50_non_vr_analog:zippleback_family 0 0 10 0 1 0x031050DD ...
EP4CE115F29 211 14 17 5 780 EP4CE115:NONE 0 0 10 0 1 0x020F70DD ...
```

With the board attached, `jtagconfig` should print the same code:

```
1) USB-Blaster [USB-0]
  020F70DD   10CL120(Y|Z)/EP3C120/..
```

Use the code (not the name). Parts share IDCODEs, and jtagconfig names a shared one after some other part: the DE2-115's EP4CE115 reads as `10CL120(Y|Z)/EP3C120/..`. quartzite matches boards by IDCODE, ignoring the top four bits, which are the silicon revision.

## If the board does not fit the abstraction

A board port should be additive. When it is not, the board has found something the shared code assumed. Change the shared code instead of forcing the board data to fit, and explain clearly in the PR.

For example, the DE2-115 found three of these issues:

### A board property core had a literal

Every display port was 8 bits, decimal point included, but the DE2-115's digits have 7 pins. The fix was a field on `Board_intf.Without_pins`, `seven_segment_decimal_point`, read by `Rtl_generator`, with `Seven_segment.to_char` accepting either width, the DE10-Lite setting it to `true`, and a negative control showing a wrong value fails an existing check. Pattern: a new `Without_pins` field, every existing board updated, the dummy board in `test/test_board_intf.ml` updated, and a check that fails without it.

### A test harness gap

`Board_sim` could read the four fixed peripherals and nothing else, so the tests couldn't see the green LEDs. `Physical.peripheral_inputs` and `peripheral_outputs` return the records typed by the board's own `Peripherals`, so core still doesn't name peripherals explicitly.

### A device fact read the wrong way

Boards were matched to the JTAG chain by jtagconfig's device name, which does not name an EP4CE115. The fix added `jtag_idcode` to `Device_intf.S`, kept the IDCODE in `Toolchain.Cable`, and matched on it. Pattern: a new `Device_intf.S` field means every device module and the test dummies in `test/test_board_intf.ml` and `test/test_memory.ml` add it.

### A board past the HIL harness's limits

No board has hit this yet. `Hil` has one register per control bank and 16 words in all ([Hardware-in-the-loop tests](on-hardware.md#hardware-in-the-loop-tests)). A board with more than 32 switches, or more than 11 displays, needs `hil.ml` to split the bank or widen `address_bits`, and the `layout` format raises if a count passes 255.

Before changing core, check that the rules still hold:

- Core names exactly four fixed peripherals: switches, keys, the LED bank and the seven-segment displays. Anything else, even something every board so far has, goes through `Peripherals`
- Polarity is applied in `Rtl_generator.create` only
- Nothing is sealed: boards, peripherals, clocks, device modules
- Anything a board might not have is absent (not zero)
