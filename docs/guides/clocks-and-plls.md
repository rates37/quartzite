# Clocks and PLLs

## The other clocks

`i.clock` is the board's primary oscillator. `i.clear` is synchronous to it. A board with more than one oscillator lists the rest in `i.other_clocks`, for example on the DE10-lite:

```ocaml
let create (i : Signal.t I.t) =
  let adc_clock = i.other_clocks.adc in   (* clock_adc_10, 10 MHz *)
  ...
```

The fields come from the board's `Clocks` module. For example, the DE10-Lite has `clk2` and `adc` in its `i.other_clocks`.

Nothing resets these domains. `clear` belongs to `clock` (the primary clock), so a register clocked by another oscillator that reads a signal from the primary domain is crossing a clock domain and needs a synchroniser.

The board's oscillators are separate oscillator crystals, so the `.sdc` puts each in its own asynchronous clock group:

```
set_clock_groups -asynchronous -group {clk50} -group {clk50_2} -group {adc_clk}
```

The timing analyser then reports a path between two of them as unanalysed instead of analysing it against a phase relationship that the hardware does not have. Every signal crossing from one group to another should be resynchronised with `Utilities.synchronizer`, because nothing analyses the crossing and nothing will report it going wrong. A board declares the exception through `related_clock_groups`, for two clocks that are one time base.

PLL outputs are not in here. They are signals that a design produces, not ports the board drives. See [Deriving a clock](#deriving-a-clock) below.

A clock input that the design does not read is left off of the top level, with its pin assignment and its `create_clock`. See [Pins a design does not use](../reference/quartus-project.md#pins-a-design-does-not-use). The primary clock stays whenever a register uses it. A design with entirely no registers has no clock input.

## Deriving a clock

PLLs can create clock signals at (somewhat) arbitrary frequencies. It belongs to the device (not the board), so a design reaches it through the board's:

```ocaml
module Pll = De10_lite.Device.Pll
```

Ask for the frequency in hertz:

```ocaml
let create scope (i : Signal.t I.t) =
  let config =
    Pll.Config.create
      ~input:primary_clock
      ~outputs:[ Pll.Output.create ~frequency_hz:25_175_000 () ]
      ()
    |> Or_error.ok_exn
  in
  let pll = Pll.create scope config ~clock:i.clock ~areset:i.clear in
  let pixel = List.hd_exn pll.domains in
  let tick = Utilities.With_domain.strobe_hz ~domain:pixel ~hz:1.0 in
  ...
```

There is no need for manual IP generation, `.qip` configuration, or Quartus Platform Designer (Qsys) step. The megafunction is instantiated directly with the parameters that `Config` solves for.

There are some things to know about the result:

### A PLL reaches a ratio (not an exact frequency):

One VCO feeds every output, running at the reference times an integer over an integer, and each output divides it by another integer. In the example above getting a 25.175 MHz off a 50 MHz oscillator is not one of those, and the nearest is 25.173611 MHz. `Config.actual_frequencies_hz` and `Config.error_ppm` say what frequencies/error was actually achieved, and `Config.output_clocks` gives each output as a `Clock.t`, the frequency its `Domain.t` carries. Asking for something further off than `tolerance_ppm` (100 by default), raises an error. Because the outputs share a VCO, they are solved together: 25.175 MHz and 75 MHz are each reachable alone but not reachable both at the same time.

### A PLL output comes back as a `Domain.t`:

`pll.domains` has one entry per output, in the order they were asked for, carrying the output clock, the frequency that output runs at, and its clear. Pass the domain to a helper and the helper converts a wall-clock span against the right frequency. `pll.clocks` and `pll.locked` are still there for a design if it needs the raw signals.

### The derived domain needs its own reset:

`i.clear` is a counter on the board's oscillator, and a counter on a clock that is not running until the PLL locks never counts. The clear in each domain taken from `Reset.synchronize` instead. Asserted asynchronously as soon as `locked` goes low and released synchronously once it is high.

The waveform below is from a test in `test/test_pll.ml`. `clear` is the PLL's `~areset`, which a design connects to `i.clear`. It is held for two cycles here, where the board's power-on reset holds it for 256. The simulation model of the PLL raises `locked` eight cycles after `clear` falls, and the pixel domain's clear falls two clock edges after that, once `locked` has passed through the synchroniser's two registers:

```
┌Signals──────────┐┌Waves────────────────────────────────────────────────────┐
│clock            ││┌─┐ ┌─┐ ┌─┐ ┌─┐ ┌─┐ ┌─┐ ┌─┐ ┌─┐ ┌─┐ ┌─┐ ┌─┐ ┌─┐ ┌─┐ ┌─┐ ┌│
│                 ││  └─┘ └─┘ └─┘ └─┘ └─┘ └─┘ └─┘ └─┘ └─┘ └─┘ └─┘ └─┘ └─┘ └─┘│
│clear            ││────────┐                                                │
│                 ││        └─────────────────────────────────────────────── │
│locked           ││                                        ┌─────────────── │
│                 ││────────────────────────────────────────┘                │
│pixel_clear      ││────────────────────────────────────────────────┐        │
│                 ││                                                └─────── │
└─────────────────┘└─────────────────────────────────────────────────────────┘
```

On the board, the PLL raises `locked` once its output is stable, which takes a different number of cycles from the model's eight. A design that waits on the domain's clear works with either.

### The `.sdc` gets `derive_pll_clocks` on its own:

`Pll.create` contributes it through `Build_inputs`, so a design cannot instantiate a PLL and leave the derived domain unanalysed. The alternative would be a timing report that says a design meets timing on a domain it never looked at, and is the failure this is intentionally designed to prevent.

A derived clock is related to the reference it came from and to nothing else that the `.sdc` says so it stays in no asynchronous clock group and the timing analyser relates it to the board's other oscillators. A design crossing between a PLL domain and an oscillator that is not the PLL's reference has to explicitly annotate this, and name the generated clock alongside its reference. For example:

```ocaml
Build_inputs.sdc
  [ Sdc.Derive_pll_clocks
  ; Sdc.Asynchronous_clock_groups
      [ [ "clk50"; "pixel_pll|auto_generated|pll1|clk[0]" ]
      ; [ "clk50_2" ]
      ; [ "adc_clk" ]
      ]
  ]
```

`set_clock_groups` statements accumulate, so this cuts the PLL domain from the two oscillators it doesn't derive from, and leaves the board's own statement alone. The generated clock's name is `<instance>|auto_generated|pll1|clk[<output>]`. `derive_pll_clocks` prints it during compilation as Info 332110.

Simulation works as you would expect. Cyclesim has no model for a vendor primitive, so `Pll.create` builds one when the scope is flattening, as it is under `Sim.create`. The model has `locked` arrive late: the derived clock is the same as the reference clock, because a Cyclesim simulation only has one clock.

A complete design is in [`examples/de10_lite/pixel_clock/`](../../examples/de10_lite/pixel_clock), which derives the 25.175 MHz pixel clock and blinks one LED on each of the two domains.

On the board, LEDR0 and LEDR1 blink once a second, one on the oscillator and one on the derived clock, and they stay in step. LEDR9 shows the `locked` signal, and the displays read the counters the library solved for.
