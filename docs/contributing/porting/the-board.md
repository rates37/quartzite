# The board library

## The board library

### The library

`src/boards/myboard/dune`:

```lisp
(library
 (public_name quartzite.myboard)
 (name quartzite_myboard)
 (libraries base hardcaml quartzite quartzite_myfamily)
 (preprocess
  (pps ppx_hardcaml ppx_jane)))
```

The library is `quartzite_<board>`, with the board's name lowercased and punctuation turned into underscores, e.g., `quartzite_de10_lite`, `quartzite_de2_115`.

### `pins.ml`: the pin table

Generate the table from the vendor's `.qsf`:

```bash
quartzite import-qsf DE2_115_Computer.qsf > src/boards/myboard/pins.ml
dune build @fmt --auto-promote
```

The output has one value per port, built with `Pin.bus` where the port is indexed and `Pin.scalar` where it is not, with the I/O standard the file gives each pin. Port names are the vendor's, in lowercase because Hardcaml emits lowercase. Bus bits are sorted by index, and a bus that changes I/O standard or skips an index becomes several `Pin.bus` calls. The file compiles as written, with one group per port:

```ocaml
let dram_ba = Pin.bus ~port:"dram_ba" ~io_standard:Lvttl_3v3 [ "PIN_U7"; "PIN_R4" ]

let hex3 =
  List.concat
    [ Pin.bus ~port:"hex3" ~io_standard:Volts_2v5 [ "PIN_V21"; "PIN_U21" ]
    ; Pin.bus ~port:"hex3" ~io_standard:Lvttl_3v3 ~first_index:2 [ "PIN_AB20"; (* ... *) ]
    ]
;;
```

Standard error reports how many pins were read and counts every line that assigns neither a location nor an I/O standard, by its first word. A file that reads fewer pins than expected shows up here:

```
read 525 pin assignments from DE2_115_Computer.qsf
ignored 33 lines that assign no location or I/O standard:
     22 set_global_assignment
     11 set_instance_assignment
```

`CURRENT_STRENGTH_NEW` and `SLEW_RATE` are among the instance assignments ignored. Add them to the pins that need them by hand.

The port names are the vendor's, so the grouping is yours to do. A `TODO` at the top of the output is a reminder to organise the ports. Keep the ports the board's fixed peripherals use, put them in the groups below, and delete the rest until a peripheral needs them. The DE2-115 table is the `sw`, `key`, `ledr`, `ledg`, `hex0` to `hex7` and three `clock` values of the generated file, regrouped / checked:

```ocaml
(* myboard/pins.ml *)

(* The <board> pin table.

   Extracted from <where the reference came from>. A trimmed copy of that file is
   committed at test/reference/myboard.qsf, and [Board_tests] checks this table against
   it. *)

open! Base
open Quartzite

let clocks =
  [ Pin.scalar ~port:"clock_50" ~io_standard:Lvttl_3v3 "PIN_Y2"
  ; Pin.scalar ~port:"clock2_50" ~io_standard:Lvttl_3v3 "PIN_AG14"
  ]
;;

let switches =
  Pin.bus ~port:"sw" ~io_standard:Volts_2v5 [ "PIN_AB28"; "PIN_AC28"; (* ... *) ]
;;

let keys =
  Pin.bus ~port:"key" ~io_standard:Volts_2v5 [ "PIN_M23"; "PIN_M21"; "PIN_N21"; "PIN_R24" ]
;;

let leds = Pin.bus ~port:"ledr" ~io_standard:Volts_2v5 [ (* ... *) ]

let seven_segment =
  List.concat
    [ Pin.bus ~port:"hex0" ~io_standard:Volts_2v5 [ (* seven or eight locations *) ]
    ; Pin.bus ~port:"hex1" ~io_standard:Volts_2v5 [ (* ... *) ]
    ]
;;

let groups =
  [ "clocks", clocks
  ; "switches", switches
  ; "keys", keys
  ; "leds", leds
  ; "seven_segment", seven_segment
  ]
;;

let all = List.concat_map groups ~f:snd
```

The `.mli` is one val per group, each with a line saying what the group covers and anything a reader might otherwise get wrong:

```ocaml
(* myboard/pins.mli *)
open! Base
open Quartzite

(** The <board> pin table.

    Extracted from <where the reference came from>. A trimmed copy of that file is
    committed at [test/reference/myboard.qsf], and [Board_tests] checks this table
    against it. *)

(** The two 50 MHz oscillators, in the order [Myboard] declares them. *)
val clocks : Pin.t list

(** The eighteen slide switches, [sw0] to [sw17]. *)
val switches : Pin.t list

(* ... *)

(** Every group above, named, in the order they appear in the generated [.qsf]. *)
val groups : (string * Pin.t list) list

(** Every pin in [groups], flattened. *)
val all : Pin.t list
```

Rules the checks enforce:

- Every pin has an explicit `io_standard`: A pin with no `IO_STANDARD` assignment defaults to 2.5 V, not the project setting, and a 2.5 V pin in a 3.3 V bank is unfittable. There is no way to leave it out through `Pin`, and the conformance suite checks the generated `.qsf` has one standard per location
- Bus bits are least significant first: The first location in the list is bit `first_index`, which defaults to 0. `import-qsf` orders them by bit number. Intel's files list buses in either direction, so keep that order when editing a bus by hand
- A bus that straddles two I/O standards is two buses: On the DE2-115, segments 0 and 1 of HEX3 are 2.5 V and 2 to 6 are 3.3-V LVTTL, which is the `hex3` above
- A display port is seven pins, or eight with the decimal point as bit 7, named `<seven_segment_port><index>`
- No location is used twice. This is checked by the tests.

The I/O standards in `Io_standard` are `Lvttl_3v3`, `Lvcmos_3v3`, `Schmitt_trigger_3v3`, `Lvttl_3v0`, `Lvcmos_3v0`, `Volts_2v5`, `Volts_1v8`, `Volts_1v5`, `Volts_1v2`, `Lvds`, `Sstl_2_class_i`, `Sstl_18_class_i`, and `Other of string` for anything else, as in the `.qsf`. `Io_bank.vccio_volts` gives each its supply voltage.

The table doesn't need every pin. The DE2-115 table has 108 of the reference's 525: the clocks, switches, keys, LEDs and displays. A peripheral's pins arrive with the peripheral, since a pin that isn't used by any RTL port doesn't belong in the `.qsf`.

Once the board is registered ([Registering the board](#registering-the-board)), compare the table against the vendor file from the command line:

```
$ quartzite pins -board de2_115 -check DE2_115_Computer.qsf
0 differences in de2_115's 108 pins. The .qsf assigns 417 more.
```

It prints one line per pin that differs. A pin the `.qsf` assigns and the table leaves out is counted and is not a failure. `Board_tests` runs the same comparison against the committed copy of the reference ([The vendor reference](tests.md#the-vendor-reference)).

### `clocks.ml`: the clock inputs

A board lists every clock input as a `Clock.t`, picks one as the primary, and names the rest in a `Board_intf.Clocks` so a design writes `i.other_clocks.clk2` instead of indexing.

`src/boards/de2_115/clocks.ml`:

```ocaml
open! Base
open Quartzite

module Oscillator = struct
  (* Intel's port names in lowercase. The DE2-115 user manual calls these CLOCK_50,
     CLOCK2_50 and CLOCK3_50. *)
  let clk1 = { Clock.name = "clk50"; port = "clock_50"; frequency_hz = 50_000_000 }
  let clk2 = { Clock.name = "clk50_2"; port = "clock2_50"; frequency_hz = 50_000_000 }
  let clk3 = { Clock.name = "clk50_3"; port = "clock3_50"; frequency_hz = 50_000_000 }
  let all = [ clk1; clk2; clk3 ]
end

type 'a t =
  { clk2 : 'a
  ; clk3 : 'a
  }
[@@deriving sexp_of, hardcaml]

let clocks = { clk2 = Oscillator.clk2; clk3 = Oscillator.clk3 }
```

- `Clock.name` is the name in the `.sdc`. `Clock.port` must equal the pin table's port
- The record's fields are what a design types. Name them for what the clock is for where that is fixed (e.g., the `adc` on the DE10-Lite), or by number if their purpose is not fixed/intentional
- The primary clock is not another field. A design reaches it as `i.clock`
- A board with one clock uses `module Clocks = Board_intf.No_other_clocks`

`Board.Make` checks that the primary is in `clocks`, that every field's clock is too and is not the primary, that no clock is named twice, and that every non-primary clock has a field.

The board also says which of its oscillators share a time base, in `related_clock_groups` on `Basic`. Separate crystals share none, so `[]` for both DE boards and very likely for others. The `.sdc` then puts each oscillator in its own asynchronous clock group. Write a group only where two `Clock.t` values are one physical time base, such as one oscillator reaching two pins. PLL outputs never go here. They are signals a design produces, and a design with one contributes its own group through `Build_inputs.sdc`; see `Constraints.sdc`.

The `.mli` must keep the record transparent, otherwise `i.other_clocks.clk2` stops compiling:

```ocaml
type 'a t =
  { clk2 : 'a
  ; clk3 : 'a
  }
[@@deriving sexp_of]

include Interface.S with type 'a t := 'a t

val clocks : Clock.t t
```

### The board module

`myboard.ml` defines `Basic : Board_intf.Basic` and applies `Board.Make`. You can start by copying `src/boards/de2_115/de2_115.ml`:

```ocaml
open! Base
open Quartzite

(* [Basic] defines its own [Pins], [Clocks] and [Peripherals]. Aliases keep the
   modules of this directory reachable inside it. *)
module Pin_table = Pins
module Board_clocks = Clocks
module Board_peripherals = Peripherals

let clk1 = Board_clocks.Oscillator.clk1
let clk2 = Board_clocks.Oscillator.clk2
let clk3 = Board_clocks.Oscillator.clk3

module Basic = struct
  let name = "DE2-115"
  let device = "EP4CE115F29C7"

  module Device = Quartzite_cyclone4.Device_ep4ce115

  let clocks = Board_clocks.Oscillator.all
  let primary_clock = clk1

  module Clocks = Board_clocks

  let related_clock_groups = []
  let num_seven_segment = 8
  let seven_segment_decimal_point = false

  (* Port names come from the pin table. *)
  module Switches = Board_intf.Port (struct
      let name = (List.hd_exn Pin_table.switches).port
      let width = 18
    end)

  module Keys = Board_intf.Port (struct
      let name = (List.hd_exn Pin_table.keys).port
      let width = 4
    end)

  module Leds = Board_intf.Port (struct
      let name = (List.hd_exn Pin_table.leds).port
      let width = 18
    end)

  let seven_segment_port = "hex"
  let keys_active_low = true
  let seven_segment_active_low = true

  (* There is no timing to analyse on switches,  keys, LEDs and displays. The green
     LEDs' false path comes from
     [Peripherals]. *)
  let sdc_constraints =
    [ Sdc.false_path_from_pins (List.concat [ Pin_table.switches; Pin_table.keys ])
    ; Sdc.false_path_to_pins (List.concat [ Pin_table.leds; Pin_table.seven_segment ])
    ]
  ;;

  module Pins = struct
    let core =
      List.concat
        [ Pin_table.clocks
        ; Pin_table.switches
        ; Pin_table.keys
        ; Pin_table.leds
        ; Pin_table.seven_segment
        ]
    ;;
  end

  module Peripherals = Board_peripherals

  let global_assignments = []
  let raw_qsf_lines = []

  let message_policy =
    Message_policy.create
      [ Message_policy.allow
          169177
          ~because:
            "AN 447, raised for the three 3.3 V clock inputs. The rest of the board's \
             I/O is 2.5 V, and the clocks are assigned whether or not a design reads \
             them, so every design on this board emits it"
      ]
  ;;
end

include Board.Make (Basic)
module Device = Quartzite_cyclone4.Device_ep4ce115
module Clocks = Board_clocks
module Peripherals = Board_peripherals
```

The aliasing at the top is important. Inside `Basic`, `module Pins = struct ... end` shadows the directory's `Pins`, so `Pin_table` is how the nested definition still reaches the table. The aliases at the bottom keep `De2_115.Device.Pll.t` equal to `Quartzite_cyclone4.Pll.t` and the peripherals' record fields visible.

The table below shows every field of `Basic`, and what `Board.Make` does with it:

| Field                                         | Rule                                                                                                                                                                                          | Checked by                                                                                                                        |
| --------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------- |
| `name`                                        | Human name, e.g., `"DE2-115"`. `Board.Make` derives `sanitised_name` from it (`de2_115`), which names the top module `de2_115_top` and the default project                                    |                                                                                                                                   |
| `device`                                      | Full ordering code                                                                                                                                                                            | `Board.Make`: must start with `Device.part`                                                                                       |
| `module Device`                               | The device module                                                                                                                                                                             | type                                                                                                                              |
| `clocks`, `primary_clock`, `module Clocks`    | [`clocks.ml`: the clock inputs](#clocksml-the-clock-inputs)                                                                                                                                   | `Board.Make`                                                                                                                      |
| `related_clock_groups`                        | Which oscillators share a time base. `[]` for separate crystals, which is the usual case                                                                                                      | `Board.Make`; conformance suite, every clock in one group of the `.sdc`                                                           |
| `module Switches`, `Keys`, `Leds`             | `Board_intf.Port` with the port name from the pin table and the width, or `Interface.Empty` for one the board lacks. `Board.Make` derives `num_switches`, `num_keys` and `num_leds` from them | `Board.Make`: one port of at least one bit or none, and the port must be in `Pins.core`                                           |
| `num_seven_segment`                           | 0 or more. 0 means no displays                                                                                                                                                                | `Board.Make`                                                                                                                      |
| `seven_segment_decimal_point`                 | `true` if each `hex<n>` has 8 pins                                                                                                                                                            | conformance suite, ports against pins                                                                                             |
| `seven_segment_port`                          | Prefix: digits are `hex0` to `hex<n-1>`                                                                                                                                                       | `Board.Make`: every digit's port must exist                                                                                       |
| `keys_active_low`, `seven_segment_active_low` | From the schematic                                                                                                                                                                            | conformance suite, through the simulator                                                                                          |
| `sdc_constraints`                             | False paths for mechanical inputs and human-watched outputs, built from pin groups                                                                                                            | golden `.sdc`                                                                                                                     |
| `module Pins` with `core`                     | Clocks, switches, keys, LEDs, displays. Not peripherals                                                                                                                                       | `Board.Make`, suite                                                                                                               |
| `module Peripherals`                          | [Peripherals](peripherals.md). `Peripheral.None` if nothing yet                                                                                                                               | type                                                                                                                              |
| `global_assignments`                          | Name and value for each `set_global_assignment` this board needs. Often `[]`                                                                                                                  | golden `.qsf`                                                                                                                     |
| `raw_qsf_lines`                               | `.qsf` lines that are not a global assignment. `[]` on every board so far                                                                                                                     | golden `.qsf`                                                                                                                     |
| `message_policy`                              | An `allow` rule per message code every design on this board emits, each with its `~because`. `Message_policy.empty` until a compile shows one                                                 | conformance suite: no code ruled on twice, none already in `Message_policy.always_allowed`, every rule has a reason, no `fail_at` |

The rows naming `Board.Make` each name one of the checks it runs, e.g., `Board.check_clocks`, `check_named_clocks`, `check_related_clock_groups`, `check_device`, `check_counts`, `check_port_names` and `check_io_banks`. All seven are in `board.mli` and take the board as a first-class module.

On \*\*polarity: if pressing a key pulls the pin low, use `keys_active_low = true`. If driving a segment pin low lights it (common anode), use `seven_segment_active_low = true`. `Rtl_generator` applies the inversion. A design and a test see positive logic only, so never write `~:` for polarity anywhere else.

On `sdc_constraints`: false-path the switches and keys (using `false_path_from_pins`) and the LEDs and displays (using `false_path_to_pins`). Build the lists from the pin table so a change there carries through automatically. Do NOT false-path everything. E.g., VGA and SDRAM outputs will still need real analysis.

On `global_assignments`: add only assignments a compile shows are needed. The DE10-Lite names the MAX 10 configuration pins. The DE2-115 needed nothing: the EPCS device the vendor project names in the `.qsf` is given to `quartus_cpf` instead. Write the name and the value, not the line:

```ocaml
let global_assignments =
  [ "ENABLE_CONFIGURATION_PINS", "OFF"; "ENABLE_BOOT_SEL_PIN", "OFF" ]
;;
```

Quotes go in the value if Quartus requires them, as in `"INTERNAL_FLASH_UPDATE_MODE", {|"SINGLE IMAGE WITH ERAM"|}`, because it has spaces.

An assignment that a device or a design also sets does not belong here and is unnecessary. `Constraints.qsf` assembles the board's assignments, the device's and the design's, and raises if one name comes out with two values, because Quartus keeps the last one it reads and the other would never reach the fitter. This way, ambiguity in assignments is avoided / conflicts are flagged. The MAX 10 configuration mode is set by the device, for that reason.

`raw_qsf_lines` is the escape hatch for a line that is not a `set_global_assignment`. Nothing checks what goes in it, so a global assignment written there is invisible to the collision check above, so this should be used sparingly. The lines go after the global assignments and before the pin table, so a pin line for the same pin and setting comes later and wins.

`Board.Make` also runs `Io_bank.check` over `Pins.all` with the device's bank map. A bank holding two voltages fails at link time, which means `dune runtest` fails with:

```
("Board's pin table cannot be fitted" (board DE10-Lite)
  "I/O bank 6 has pins requiring different supply voltages\
 \n  3.3 V: hex1[1] (PIN_D18), and 29 others\
 \n  2.5 V: clock2_50 (PIN_N14)")
```

A location the package has no signal pin at fails the same way.

### The board's `.mli`

Write the signature out field by field, with module aliases for `Device`, `Clocks` and `Peripherals`. Include the values `Board.Make` adds, `sanitised_name` among them. Copy `src/boards/de2_115/de2_115.mli`. Do not write `include Board_intf.S with module Device = ...`: a `with module` constraint re-seals the nested modules, meaning a design can no longer name a peripheral's record fields.

```ocaml
module Device = Quartzite_cyclone4.Device_ep4ce115
module Clocks = Clocks
module Peripherals = Peripherals

val num_seven_segment : int

(** [false]: the digits have seven segments and no decimal point. *)
val seven_segment_decimal_point : bool
```

Document each board-specific value: which physical clock each `clkN` is, and what the peripherals are.

## Registering the board

The command line and the examples list boards in one place, `bin/boards/quartzite_boards.ml`:

```ocaml
let all : Board_entry.t list =
  [ { id = "de10_lite"
    ; library = "quartzite.de10_lite"
    ; module_path = "Quartzite_de10_lite.De10_lite"
    ; board = (module Quartzite_de10_lite.De10_lite)
    }
  ; { id = "de2_115"
    ; library = "quartzite.de2_115"
    ; module_path = "Quartzite_de2_115.De2_115"
    ; board = (module Quartzite_de2_115.De2_115)
    }
  ]
;;
```

- `id` is the value `-board` takes
- `init` writes `library` and `module_path` into a new project's `dune` and design
- an example in `examples/common/` built with `BOARD=<id>` names the board as `module_path`

Add the library to the `quartzite_boards` library in `bin/boards/dune`:

```lisp
 (libraries quartzite_cli quartzite_de10_lite quartzite_de2_115))
```

That gives the board everything the command line does, and every example in `examples/common/` through `BOARD=`: `quartzite boards`, `pins -board`, `init -board`, `flash` finding the board from the `.qsf`'s `DEVICE` line, and `doctor` recognising it on the JTAG chain by IDCODE.

The templates under `templates/` don't name a board. `init` substitutes the library and module path, and the design takes its widths from the board.

```
$ quartzite boards
de2_115: DE2-115
  device       EP4CE115F29C7, Cyclone IV E
  counts       18 switches, 4 keys, 18 LEDs, 8 seven-segment displays
  clocks       clk50 50 MHz on clock_50 (primary), clk50_2 50 MHz on clock2_50, clk50_3 50 MHz on clock3_50
  peripherals  green_leds
  flash image  .jic, into an external EPCS64
  library      quartzite.de2_115, module Quartzite_de2_115.De2_115
```
