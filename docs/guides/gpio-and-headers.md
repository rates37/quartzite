# GPIO and headers

> Most of the headers are 3.3 V and not 5 V tolerant. A 5 V signal on a pin can damage/destroy the FPGA. Many Arduino shields are 5 V and need a level shifter. Check each board's page for its header voltage and any jumper that sets it.

## Description

Many boards have a header of general-purpose IO pins, each of which a design can read or drive. `Quartzite_drivers.Gpio` drives one, applied to each header's pins on each board. Every pin starts floating, so a pin the design does not mention never drives what is connected to it.

## Currently Supported Headers on Supported Boards:

| Board                               | Header         | Field                 | Pins                    |
| ----------------------------------- | -------------- | --------------------- | ----------------------- |
| [DE10-Lite](../boards/de10-lite.md) | JP1, 2x20      | `peripherals.gpio`    | 36, `gpio[0]` to `[35]` |
| [DE10-Lite](../boards/de10-lite.md) | Arduino Uno R3 | `peripherals.arduino` | 16, D0 to D15           |
| [DE2-115](../boards/de2-115.md)     | JP5, 2x20      | `peripherals.gpio`    | 36, `gpio[0]` to `[35]` |

Each header has its own module in the board's `Peripherals`: `Peripherals.Gpio`, and on the DE10-Lite `Peripherals.Arduino`. Both have (roughly) the same functions.

On the Arduino header, pin `n` is the one labelled `Dn` for D0 to D13. Pins 14 and 15 are SDA and SCL, the two above AREF. The header's six analog pins go to the MAX 10's ADC (not to these pins). Its reset line is an input only, as `peripherals.arduino_reset_n`.

## Simple Example:

```ocaml
module Gpio = Quartzite_de10_lite.Peripherals.Gpio

let create (i : Signal.t I.t) =
  let header = i.peripherals.gpio in
  Gpio.weak_pull_up (Gpio.Pin.of_index 1);
  { empty_output with leds = uresize (Gpio.read header (Gpio.Pin.of_index 1)) num_leds }
  |> O.update_peripherals ~f:(fun p ->
    { p with gpio = Gpio.drive Gpio.tristated (Gpio.Pin.of_index 0) i.switches.:(0) })
```

This drives pin 0 with the first switch and shows pin 1 on the first LED.

- Reading: `Gpio.read header pin` returns the level on a pin, regardless of whether the design drives it
- Driving: `Gpio.drive outputs pin value` drives one pin. Start from `Gpio.tristated`, every pin floating, and add each pin the design drives.
- Stopping: `Gpio.set_input` stops driving a pin.
- Pull-ups: `Gpio.weak_pull_up pin` turns on the FPGA's pull-up resistor on a pin, so it reads 1 with nothing connected.

The Arduino header works the same way through `Peripherals.Arduino`:

```ocaml
module Arduino = Quartzite_de10_lite.Peripherals.Arduino

  |> O.update_peripherals ~f:(fun p ->
    { p with arduino = Arduino.drive Arduino.tristated (Arduino.Pin.of_index 13) blink })
```

A pin read from outside the design's clock is asynchronous. Be sure to pass it through `Utilities.synchronizer` before using it. See [Buttons and clock domains](buttons-and-clock-domains.md).

## Simulating it

`Gpio.Sim` is whatever is on the other side of the header: jumpers between pins, and pins driven from outside. It resolves each set of connected pins to one level, and raises if two drivers disagree:

```ocaml
let header = Gpio.Sim.create () in
Gpio.Sim.jumper header (Gpio.Pin.of_index 0) (Gpio.Pin.of_index 1);
Sim.attach sim (fun o i -> Gpio.Sim.model header o.gpio i.gpio)
```

A pin that isn't driven will read `false` (or `true` with `Gpio.Sim.create ~undriven:true ()`). The model has no pull-ups, so a test of a design that uses `Gpio.weak_pull_up` passes `~undriven:true`.

## Compiling it

You don't need to write constraints manually. Hardcaml doesn't support bidirectional ports, so the generated module has three ports for the header: `gpio_i`, `gpio_o` and `gpio_oe`. The pin-facing module (the top level that Quartus will compile) joins them into `inout` pins. A pin the design drives and reads is `inout`, one it only drives is `output`, one it only reads is `input`, and one it does neither with is left off. See [Pins a design does not use](../reference/quartus-project.md#pins-a-design-does-not-use). A simulation runs the top level without that `inout` wrapper module.

## Misc

`Gpio.Make` takes any list of pins, in index order, which is how each board applies it to each header. A driver for a part on a header, such as an SPI device, uses the same `I` and `O` records: read with `Gpio.read`, drive with `Gpio.drive`, and give the result to the board's header field.
