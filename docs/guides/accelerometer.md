# The accelerometer

## What it is

The Analog Devices ADXL345 is a 3-axis accelerometer, wired to the FPGA by SPI. `Quartzite_drivers.Adxl345` configures it and reads a sample from it each time there is a new one ready. A design gets three signed counts (one per axis).

## Which boards have it as a Peripheral

| Board                               | Field Name                  |
| ----------------------------------- | --------------------------- |
| [DE10-Lite](../boards/de10-lite.md) | `peripherals.accelerometer` |

## Example design:

```ocaml
module Accelerometer = Quartzite_de10_lite.Peripherals.Accelerometer

let create (i : Signal.t I.t) =
  let domain = primary_domain i in
  let sample, pins =
    Accelerometer.create domain ~pins:i.peripherals.accelerometer
  in
  (* sample.valid is high for one cycle with each new sample;
     sample.value.x, .y and .z are signed 16-bit counts. *)
  ...
  |> O.update_peripherals ~f:(fun p -> { p with accelerometer = pins })
```

`create` takes `?range` (default `G2`) and `?data_rate` (default `Hz_100`). The data rates are `Hz_12_5`, `Hz_25`, `Hz_50`, `Hz_100`, `Hz_200` and `Hz_400`. The domain's clock must be at least 16 MHz. The driver divides that clock down to make SCLK, which runs at about 2 MHz and never above it (the chip has a 5 MHz limit). A slower clock leaves too few cycles per SCLK half period to read the chip's output, so `create` raises.

Each axis is a signed count. The range sets how many bits the count uses, and a reading beyond the range clamps at the end:

| Range | Bits | Counts        |
| ----- | ---- | ------------- |
| `G2`  | 10   | -512 to 511   |
| `G4`  | 11   | -1024 to 1023 |
| `G8`  | 12   | -2048 to 2047 |
| `G16` | 13   | -4096 to 4095 |

The chip is in full resolution mode, so one count is about 3.9 mg at every range: 1 g reads about 256. The range sets the headroom, not the resolution. A part can differ from 256 by a few percent.

Counts are sign extended to 16 bits so compare them using signed operators, e.g., `<+.`, and widen them with `sresize`. On the DE10-Lite with the board flat, Z reads about 256 and X and Y about 0. X runs along the row of LEDs.

## Simulating the accelerometer

`Quartzite_drivers.Adxl345_model` is the chip. It decodes the SPI pins cycle by cycle, keeps the register file, and makes samples at the configured rate once measurement is on. It raises when the pins break the chip's rules, e.g., SCLK faster than 5 MHz, CS high for less than 150 ns between transactions, or a write to a read-only register. The driver stays inside these rules, so the model only raises if a change to the driver breaks one. The model also records every transaction, so a test can print what the driver sent:

```ocaml
let chip = Adxl345_model.create ~clock_hz:50_000_000 () in
Sim.attach sim (fun o i ->
  Accelerometer.Model.model chip o.accelerometer i.accelerometer);
Adxl345_model.set_acceleration chip ~x:0.5 ~y:0.0 ~z:1.0;
...
Adxl345_model.transactions chip
```

This prints the following. The acceleration set above is 0.5 g on X and 1 g on Z, which at 256 counts per g is `0x0080` and `0x0100`. Each axis is two bytes, low byte first, so the six bytes read are X, Y, then Z:

```
write 0x31: 08
write 0x2C: 0A
write 0x2E: 80
write 0x2D: 08
read  0x32: 80 00 00 00 00 01
```

At 100 Hz a sample is 500,000 cycles at 50 MHz. Tests run faster with `~data_rate:Hz_400`, which is 125,000 cycles.

## Compiling it

You don't need to write any constraints. SCLK is about 2 MHz, so each pin changes at most once every 250 ns, far slower than the clock. The driver gives the pins false paths.

A design that does not use the accelerometer has its output pins tied to a constant, and Quartus reports them with warning 13410. A message policy for the design needs to allow it.

## Advanced

### What the driver does

1. It writes four registers: `DATA_FORMAT` (full resolution, the range), `BW_RATE` (the data rate), `INT_ENABLE` (DATA_READY on INT1) and `POWER_CTL` (measurement mode)
2. Then each time INT1 is high, it reads all six data registers in one transaction. Reading them clears the interrupt. INT1 passes through two registers first for synchronisation, because it is not synchronous to the clock

The chip powers up in standby. Without the `POWER_CTL` write it reads all zeros.
