# Writing a driver

This document is for a contributor adding support for a part that sits on a board, such as a memory chip, a sensor or a connector.

The worked example is `Adxl345`, the accelerometer driver in `src/drivers/adxl345.ml`. It is small and has every piece: a functor over pins, an SPI state machine, constraints, and a chip model.

## What is a 'driver' in quartzite

A driver is the Hardcaml that drives one kind of part, written once and can be applied by every board that has the part. It is located in `src/drivers/`, in the library `quartzite.drivers`.

Rule: A driver never names a board. Things like pins, bus wisth, etc. may vary between boards, but the driver itself should remain board-agnostic. See [Architecture](architecture.md).

## The shape

Every driver in `src/drivers/` has the same shape. `Adxl345.Make` is the whole of it:

```ocaml
module Make (_ : sig
    val pins : Pin.t list            (* the board's pins for this part *)
  end) : sig
  module I : sig type 'a t = { sdo : 'a; int : 'a } ... end
  module O : sig type 'a t = { cs_n : 'a; sclk : 'a; sdi : 'a } ... end

  val pin_groups : (string * Pin.t list) list
  val sdc_constraints : Sdc.t list
  val tristate_ports : Tristate_wrapper.Port.t list

  val create
    :  ?range:Range.t
    -> ?data_rate:Data_rate.t
    -> Domain.t
    -> pins:Signal.t I.t
    -> (Signal.t, Signal.t Axes.t) With_valid.t2 * Signal.t O.t

  module Model : sig
    val model : Adxl345_model.t -> Bits.t ref O.t -> Bits.t ref I.t -> unit
  end
end
```

| Part                 | Description                                                                                                                      |
| -------------------- | -------------------------------------------------------------------------------------------------------------------------------- |
| the functor argument | the pins, and anything else that differs between boards: geometry, widths, a chip's timing, etc.                                 |
| `I`, `O`             | the part's pins as the design reads and drives them, named after the pins' ports so a board's bundle doesn't need `[@rtlprefix]` |
| `pin_groups`         | the pins, named, for the `.qsf`                                                                                                  |
| `sdc_constraints`    | the timing constraints for those pins                                                                                            |
| `tristate_ports`     | the bidirectional pins (if any). Empty for the ADXL345                                                                           |
| `create`             | the circuit. It takes a `Domain.t` and the board's `I`, and returns what the design uses and the `O` for the board               |
| `Model` or `Sim`     | the part for simulation                                                                                                          |

A board applies the functor in its `peripherals.ml` and adds the result to its bundle. Settings a design chooses, such as the range, are arguments to `create`, not to the functor.

Check the arguments when applied. A driver runs the private `Pin_check` on its pin table in a `let () =` inside the functor, so a wrong table should fail when the board is linked:

```ocaml
let () =
  Pin_check.check
    ~driver:"ADXL345"
    ~ports:
      (Pin_check.pads
         ~ports:(I.to_list I.port_names_and_widths @ O.to_list O.port_names_and_widths)
         ~tristates:tristate_ports)
    ~pins:Config.pins
```

A driver that takes an interface from the design, such as a memory request or a colour, checks its widths with the private `Width_check.Make (Request)`, so a wrong width fails. Raise for these as they are programmer errors. A value the driver cannot work with, such as the ADXL345's clock below 16 MHz, should also raise.

## Three rules

### 1. Every driver has a simulation model.

Without one, a design using the part cannot be tested without the board.

### 2. A driver doesn't rely on a specific board

### 3. Timing constraints should come from the datasheet where possible

A pin with a clock relationship gets real input and output delays, computed from the part's setup, hold and access times, with the datasheet and revision listed in a comment. For example, `vga.mli` cites the ADV7123 datasheet's setup and hold times, and the `Sram.Chip` cites the IS61WV102416BLL's datasheet.

A false path is right when no clock relationship exists to constrain. Consider the ADXL345 example: SCLK runs at just under 2 MHz, so each pin changes at most once every 250 ns. The driver samples SDO on its own clock, through two registers, which is well inside that window.

```ocaml
let sdc_constraints =
  [ Sdc.false_path_to_pins
      (List.concat_map [ "g_sensor_cs_n"; "g_sensor_sclk"; "g_sensor_sdi" ] ~f:pin_of)
  ; Sdc.false_path_from_pins
      (List.concat_map [ "g_sensor_sdo"; "g_sensor_int" ] ~f:pin_of)
  ]
```

A GPIO header is another case. It connects to arbitrary, unknown hardware, so `Gpio` false-paths every pin, and a driver for a specific part on the header can add its own delays. In the `.mli`, document why a pin has a false path.

## Bidirectional pins

A Hardcaml circuit has no `inout`. A bidirectional pin is three ports on the top level: the input level read, the value driven, and an output enable. The driver declares them in `tristate_ports`, and then the generated pin wrapper joins them into one `inout` for the Quartus top level module:

```ocaml
(* in Gpio.Make *)
let tristate_ports =
  [ { Tristate_wrapper.Port.pad = "gpio"       (* the pins' port name and the inout *)
    ; width = 36
    ; input = "gpio_i"
    ; output = "gpio_o"
    ; output_enable = "gpio_oe"                (* bit n set drives pin n *)
    } ]
```

`I` carries the input port and `O` the output and enable, with names matched to the top-level ports. `Board.Make` checks each tristate port against the board's records. The SDRAM and SRAM data buses work the same way, with `dq`, and `dq_oe` as the enable.

## Intel IP or Hardcaml

As a general rule of thumb, write the driver in Hardcaml unless only Intel IP can reach the hardware or the toolchain.

Use Intel IP if nothing else can do the job. For example:

- the PLL, `altpll`
- the JTAG hub: `altera_avalon_jtag_uart`, `altera_jtag_avalon_master`, and In-System Sources and Probes
- the MAX 10's modular ADC and its on-chip flash

Write everything else in Hardcaml, with a simulation model. GPIO, VGA, SRAM and the ADXL345 are pins, counters and a shift register. Intel's nearest IP for each (PIO, Clocked Video Output, the University Program SRAM and accelerometer cores) is an Avalon-MM slave meant to sit behind a Nios II. It adds a needless Platform Designer step and no capability, and Cyclesim cannot simulate it.

\*\*An Intel IP backend beside a native driver is an exception to this rule. It is kept where the interface is hard/complex enough that a vendor-proven reference is worth having (and might offer additional guarantees, better timing, or more robust behavior). `Sdram.Intel` is an example: command timing, refresh, read latency and I/O placement are easy to get subtly wrong (and difficult to verify completely), so Intel's controller is included as an alternative, both to check the native one against, and to provide a more reliable implementation for the end user. It is optional, and the native driver is the default, as it's been seen to work fine on real boards. In simulation, `Sdram.Intel.create` builds the native controller, but this may introduce discrepancies between the simulated and actual behavior.

## Vendor IP with an `inout`

Intel's SDRAM controller drives its data pins through an `inout`, which a Hardcaml design does not support. So the IP sits in the generated pin wrapper, beside the design:

- `Wrapper_instance`: describes the module the wrapper instantiates, and connects each of its ports to a group of the board's pins (`Pins_output`, `Pins_inout`) or to a port of the core (`Core`). A driver can add one with `Build_inputs.contribute (Build_inputs.wrapper_instance instance)`
- `Core_port`: adds ports to the top level beyond the board's, for the signals between the design and that module. `Core_port.output name signal` and `Core_port.input name width` are called while the design elaborates

`Sdram.Intel.create` does both. It declares the request and response as core ports, contributes the IP's `.qsys` as a source and a `Wrapper_instance` taking the SDRAM pins, and returns the same response record as the native controller. The core's own SDRAM ports are left unconnected. [Existing RTL](../guides/existing-rtl.md) describes the mechanism from the design's side.

## Writing the model

A model is a function of the peripheral's output and input records, that a test attaches:

```ocaml
let chip = Adxl345_model.create ~clock_hz:50_000_000 () in
Sim.attach sim (fun o i -> Accelerometer.Model.model chip o.accelerometer i.accelerometer)
```

`Board_sim` calls it once per cycle, before the clock edge. It reads the outputs as they were after the previous edge of the simulation, and drives the inputs that the coming edge will sample.

### It rejects what the part should not allow

A model that accepts anything doesn't test anything. `Adxl345_model` raises on CS changing with SCLK low, CS and SCLK changing in the same cycle, SCLK faster than 5 MHz, CS high for under 150 ns, a transaction ending part way through a byte, a write to a read-only register, etc. The SDRAM model checks every gap that the datasheet sets. This ensures the user-written design that drives the peripheral follows the rules and timing constraints that the peripheral expects.

### It makes wrong values obvious or identifiable

For example, a memory model where you're reading a word that was never written returns a unique value computed from that memory address (rather than simply zero). Simliarly, outside the cycles that a read is valid, it might drive the complement of the last word (rather than keeping the last word's contents available after a readvalid signal is no longer asserted), so a controller that samples a cycle early or late is easy to identify.

### It should be observable

`Adxl345_model.transactions` records every SPI transaction, so a test can print what the driver sent and reads as a list of register writes.

### Each rule has a negative control

For every check the model makes, a test drives the pins wrong on purpose and expects the model raising. A check that has never been seen to fail might not actually prove or verify anything. `test/test_adxl345.ml` and `test/test_sdram.ml` have examples.

A model that is pure OCaml, such as `Adxl345_model`, goes in its own file and its own `.mli`. The functor's `Model` connects it to the board's records.

## Wiring it into a board

The board applies the functor in `peripherals.ml` and adds a field to each record:

```ocaml
module Accelerometer = Quartzite_drivers.Adxl345.Make (struct
    let pins = Pins.accelerometer
  end)

module I = struct
  type 'a t =
    { ...
    ; accelerometer : 'a Accelerometer.I.t
    }
  [@@deriving sexp_of, hardcaml]
end
```

It concatenates the driver's `pin_groups`, `sdc_constraints` and `tristate_ports` into the board's. Keep the bundle flat - one field per part, directly in `Peripherals.I` and `O`. Grouping parts into a sub-record puts them two levels down, and a design then needs to use a nested update to drive one. See [Peripherals](porting/peripherals.md).

## Documentation

A new driver needs:

- a `.mli` documenting `Make`, each value, the scale or units, and the pins' timing
- a guide in `docs/guides/` with the same sections as the others: What it is, Which boards have it, a small design example, Simulating it, Compiling it, Advanced/Misc
- a line in `docs/README.md`, and a link from each board's page that has the part
- an example under `examples/`, and a line on each board page's examples table
