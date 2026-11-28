# Buttons and clock domains

## Buttons, timing and crossing a clock domain

`Utilities` a few useful small cirucits. They express timing in wall-clock units and convert it against the clock the design runs on, as a `Domain.t`:

```ocaml
let domain = primary_domain i in
let pressed = Utilities.With_domain.key_pressed ~domain i.buttons.:(0) in
let count =
  reg_fb (Domain.reg_spec domain) ~enable:pressed ~width:num_leds ~f:(fun c -> c +:. 1)
in
```

A `Domain.t` encapsulates a clock, its associated clear signal, and the frequency it runs at. They can be created in many ways:

- `primary_domain` builds the board's
- `Pll.create` builds one per output
- `Domain.create` builds one by hand

Helpers under `Utilities.With_domain` take it as a parameter. The ones that count in time (`strobe_hz`, `debounce`, `key_pressed` and `pulse_stretcher`) are there since they need the domain's frequency. The ones that count in cycles are also in `Utilities`, and they take `~clock` and `~clear`.

`key_pressed` is `debounce` followed by `rising_edge`, and gives one pulse per press. Manual alternatives, like an edge detector on the pin, might work in simulation but can miscount on hardware.

The rest:

| Function                      | Description                                                       |
| ----------------------------- | ----------------------------------------------------------------- |
| `strobe`, `strobe_hz`         | a one-cycle pulse every `n` cycles, or `n` times a second         |
| `free_running_counter`        | a counter with an enable                                          |
| `debounce`                    | passes a level on once it has held for `window` (5 ms by default) |
| `rising_edge`, `falling_edge` | one-cycle pulse on a transition                                   |
| `pulse_stretcher`             | holds a pulse for a given time period                             |
| `pwm`                         | a duty cycle off a free-running counter                           |
| `synchronizer`                | synchroniser register                                             |

Use `synchronizer` on anything arriving from another clock domain or from outside the FPGA, including a button. It is one-bit width only. It raises on a multi-bit bus, because synchronising a bus bit by bit gives each bit its own arrival cycle, so instead you should use `Hardcaml.Async_fifo` there. The attribute module is passed in because core is not associated with any device:

```ocaml
let stable =
  Utilities.With_domain.synchronizer (module Quartzite_max10.Attribute) ~domain signal
```

Everything here takes the clock it runs against instead of closing over a frequency, so a test can build the same design against a slower clock. See [Testing a design](../user/testing.md).
