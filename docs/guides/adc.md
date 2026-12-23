# The on-die ADC

## What it is

The MAX 10 has a 12-bit successive-approximation ADC on the die, with up to a million conversions a second shared between the channels it converts. It measures a voltage on one of its analogue inputs, or the die temperature from its own sensing diode. quartzite drives it through Intel's Modular ADC IP, in its control core variant: a design asks for a conversion of one channel, and gets back a 12-bit code.

The ADC belongs to the FPGA, not to the board, so it is a device feature: `Device.Adc` on a device that has one.

## Which boards have it

| Board                               | Device  | Inputs a design can reach                                 |
| ----------------------------------- | ------- | --------------------------------------------------------- |
| [DE10-Lite](../boards/de10-lite.md) | 10M50DA | the Arduino header's A0 to A5, and the temperature sensor |

On the DE10-Lite, `De10_lite.arduino_analog n` is the channel pin A`n` reaches, for `n` from 0 to 5. A divider on the board halves the voltage on these pins, so they take 0 to 5 V against the ADC's 2.5 V full scale. `De10_lite.arduino_analog_divider` is that factor (2).

## The smallest design

`Adc.scan` converts a list of channels in turn and holds the latest sample of each. This shows A0 in millivolts on the seven segment displays:

```ocaml
module De10_lite = Quartzite_de10_lite.De10_lite
module Board = Design.Make (De10_lite)
module Adc = De10_lite.Device.Adc
open Board

let create scope (i : Signal.t I.t) =
  let adc_clock =
    Domain.create ~clock:i.other_clocks.adc ~clear:i.clear ~spec:De10_lite.adc_clk
  in
  let a0 =
    Adc.scan
      scope
      ~device:De10_lite.device
      ~domain:(primary_domain i)
      ~adc_clock
      ~channels:[ De10_lite.arduino_analog 0 ]
    |> List.hd_exn
  in
  let at_pin =
    uresize (Adc.to_millivolts a0.value) 14
    *: of_int ~width:2 De10_lite.arduino_analog_divider
  in
  { empty_output with
    seven_segment =
      Displays.of_alist
        (module Signal)
        ~count:num_seven_segment
        [ 0, Seven_segment.display_decimal ~digits:4 (uresize at_pin 13) ]
  }
```

The design takes a `Scope.t`, so it uses `main`, not `main_simple`.

- `domain` is the clock the design reads samples on. `adc_clock` is the clock a PLL turns into the converter's 10 MHz. On the DE10-Lite that is its 10 MHz ADC oscillator, `i.other_clocks.adc`. A clock the PLL cannot turn into exactly 10 MHz raises at elaboration.
- `device` is the FPGA's ordering code.
- `Adc.to_millivolts` gives the voltage at the ADC, 0 to 2499 mV. Multiply by the board's divider for the voltage at the pin.
- `Adc.to_celsius` turns a `Temperature_sensor` sample into whole degrees Celsius, signed, from Intel's table of one code per degree from -40 to 125. `Adc.celsius_of_code` is the same in OCaml.

`Adc.create` is the lower level: pulse `start` with a channel number from `Adc.channel_number` while `ready` is high, and a `valid` pulse later carries the sample and its channel. `ready` stays low until the conversion is under way.

[`examples/de10_lite/voltmeter`](../../examples/de10_lite/voltmeter) is a voltmeter on A0 to A5, picked with SW2:SW0, with the die temperature beside it. It averages 256 readings for each value it shows and changes the displays four times a second for easier reading.

## Simulating it

In a flattened scope, such as `Board_sim`'s, the converter is a model. `~stimulus` gives it a list of codes per channel, returned in order and then from the start again. A channel the list does not name reads 0:

```ocaml
let stimulus =
  [ De10_lite.arduino_analog 0, [ 2703 ]; Temperature_sensor, [ 3688 ] ]
```

Code 2703 is 1649 mV at the ADC, and 3688 is 20 C. The model takes as many cycles per conversion as a million a second allows, 50 at 50 MHz, and keeps the IP's handshake: it takes a command only while one is held, and answers it with the sample. The voltmeter's test in [`examples/de10_lite/voltmeter/test`](../../examples/de10_lite/voltmeter/test) uses it.

## Compiling it

`create` adds `adc_core.qsys` to the project, which Quartus generates during synthesis, and a PLL for the converter's clock. Combine `Adc.message_policy` into the design's policy. It allows the warnings the IP and the PLL bring:

| Code  | Why                                                                                             |
| ----- | ----------------------------------------------------------------------------------------------- |
| 10036 | objects assigned and never read in the generated control core                                   |
| 10273 | a value extended with x in the control core                                                     |
| 15058 | the PLL output feeds the converter's clock input, which Quartus counts as not compensated       |
| 16248 | a critical warning: the board places I/O pins near the ADC's inputs, which a design cannot move |

## Advanced

The 10M50 has two ADC blocks. `create` drives the first, which is the one the DE10-Lite wires to its header (and the other is not wired up). Every input of the block and the temperature sensor are enabled in the generated system, since the channel is chosen while the design runs.

The reference is the part's internal 2.5 V. `Adc.reference_millivolts` is 2500, and `to_millivolts` multiplies by 625 / 1024, which is exactly 2500 / 4096.
