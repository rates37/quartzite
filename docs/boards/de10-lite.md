# DE10-Lite

This is for a user with a [Terasic DE10-Lite](https://www.terasic.com.tw/cgi-bin/page/archive.pl?Language=English&CategoryNo=234&No=1021).

|              |                                                                                    |
| ---          | ---------------------------------------------------------------------------------- |
| FPGA         | Intel MAX 10, `10M50DAF484C7G`: 49,760 logic elements, 1,677,312 bits of block RAM |
| Id           | `de10_lite`                                                                        |
| Board module | `Quartzite_de10_lite.De10_lite`, in library `quartzite.de10_lite`                  |
| Flash image  | `.pof`, into the FPGA's own flash                                                  |

## What a design can use

### Inputs (`I`):

| Field               | Width | On the board  | Description                                                    |
| -------             | ----- | ------------- | -------------------------------------------------------------- |
| `clock`             | 1     | MAX10_CLK1_50 | the board's primary 50 MHz oscillator                          |
| `clear`             | 1     | (none)        | the power-on reset (high for a fixed time after configuration) |
| `other_clocks.clk2` | 1     | MAX10_CLK2_50 | a second 50 MHz oscillator (no reset)                          |
| `other_clocks.adc`  | 1     | ADC_CLK_10    | 10 MHz, for the on-die ADC (no reset)                          |
| `switches`          | 10    | SW0 to SW9    | the slide switches. Bit 0 is SW0. 1 is up                      |
| `buttons`           | 2     | KEY0, KEY1    | the push buttons. Bit 0 is KEY0. 1 is pressed                  |
| `peripherals`       |       |               | see [Peripherals](#peripherals)                                |

### Outputs (`O`):

| Field           | Width      | On the board   | Description                                                                                                                     |
| --------------- | ---------- | -------------- | ------------------------------------------------------------------------------------------------------------------------------- |
| `leds`          | 10         | LEDR0 to LEDR9 | the red LEDs. Bit 0 is LEDR0. 1 is on                                                                                           |
| `seven_segment` | 6 displays | HEX0 to HEX5   | seven segments and a decimal point each. Element 0 is HEX0 (the rightmost). See [Seven-segment displays](../guides/displays.md) |
| `peripherals`   |            |                | see [Peripherals](#peripherals)                                                                                                 |

### Peripherals:

`i.peripherals` and the `O.update_peripherals` record have these fields:

| Field             | Direction(s)  | On the board               | Description                                              | Guide                                             |
| ----------------- | ------------- | -------------------------- | -------------------------------------------------------- | ------------------------------------------------- |
| `gpio`            | in and out    | JP1, the 2x20 GPIO header  | 36 I/O pins, `gpio[0]` to `gpio[35]`                     | [GPIO and headers](../guides/gpio-and-headers.md) |
| `arduino`         | in and out    | the Arduino Uno R3 header  | 16 digital pins, D0 to D15 as `arduino_io[0]` to `[15]`  | [GPIO and headers](../guides/gpio-and-headers.md) |
| `vga`             | out           | the VGA connector          | 4 bits per colour, and both syncs                        | [VGA](../guides/vga.md)                           |
| `sdram`           | in and out    | the SDRAM chip             | 64 MB: ISSI IS42S16320D, 16 data bits                    | [SDRAM](../guides/sdram.md)                       |
| `accelerometer`   | in and out    | the ADXL345                | a 3-axis accelerometer on 4-wire SPI                     | [The accelerometer](../guides/accelerometer.md)   |

## Clocks

| Input                           | Frequency | In the design                      |
| ------------------------------- | --------- | ---------------------------------- |
| MAX10_CLK1_50 (pin `clock_50`)  | 50 MHz    | `i.clock`, with `i.clear` as reset |
| MAX10_CLK2_50 (pin `clock2_50`) | 50 MHz    | `i.other_clocks.clk2`              |
| ADC_CLK_10 (pin `clock_adc_10`) | 10 MHz    | `i.other_clocks.adc`               |

Note: the two 50 MHz oscillators are independent. A signal from one's domain to the other needs a synchroniser. Only `i.clock` has a reset. See [Clocks and PLLs](../guides/clocks-and-plls.md).

## In the FPGA

These are features of the MAX 10, reached through `De10_lite.Device`:

* The ADC: The MAX 10's analogue inputs, on the Arduino header's A0 to A5 through a divider that halves the voltage, and the die temperature. `De10_lite.arduino_analog n` is the channel pin A`n` reaches. See [The on-die ADC](../guides/adc.md).
* The user flash: 64 KB that a design reads and writes, and that survives a power cycle. See [The user flash](../guides/user-flash.md).

## Other notes

* The GPIO and Arduino headers are 3.3 V and not 5 V tolerant: Check a shield runs at 3.3 V before use

## Examples

These build for any supported board with the parts they use. They are in `examples/common/<name>/`, and the DE10-Lite is the default board: `make -C examples/common/<name> program` compiles the example and programs the board.

| Example          | Description                                                          |
| ---------------- | -------------------------------------------------------------------- |
| `board_tour`     | a scanner on the LEDs, a seconds counter, switches on the displays   |
| `reaction_timer` | a reaction timer and a stopwatch on the keys and displays            |
| `jtag_console`   | a text console to the host over the JTAG cable                       |
| `jtag_registers` | registers and block RAM the host reads and writes over JTAG          |
| `probe_counter`  | a counter read and controlled from the host, with no register map    |
| `gpio_loopback`  | a loopback through the GPIO header with one jumper                   |
| `vga_bars`       | colour bars over VGA at 640x480                                      |
| `vga_console`    | a text console on a monitor. Typed into from the host                |
| `vga_trails`     | a pen bouncing round a framebuffer, with a crosshair layer over it   |
| `pong`           | Pong against a bot built in hardware, on a monitor                   |

These are written for the DE10-Lite, in `examples/de10_lite/<name>/`:

| Example            | Description                                                 |
| ------------------ | ----------------------------------------------------------- |
| `dimmer`           | a brightness ramp across the LEDs using PWM                 |
| `pixel_clock`      | a 25.175 MHz clock from the PLL, one blinking LED per clock |
| `persistent`       | a value kept in the MAX 10's user flash over a power cycle  |
| `popcount`         | a design whose logic is a hand-written Verilog module       |
| `sdram_test`       | writes and reads back every word of the SDRAM               |
| `tilt_meter`       | a level on the LEDs from the accelerometer                  |
| `voltmeter`        | the Arduino analogue pins in volts, and the die temperature |

See [the examples](../../examples/README.md).
