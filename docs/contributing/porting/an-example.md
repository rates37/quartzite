# An example design

## An example design

Every board has `examples/<board>/board_tour/`, a design that uses most parts of the board that a design can reach. It is the hardware test in [On the hardware](on-hardware.md), the model for users, and is simulated by `dune runtest`.

```
examples/de2_115/board_tour/
  board_tour.ml     # the design, as a library so test/ can simulate it
  main.ml           # main_simple with the permitted warning codes this design causes
  dune
  Makefile          # PROJECT, TARGET, and an include of examples/example.mk
  test/dune
  test/test_board_tour.ml
```

`dune`:

```lisp
(library
 (name board_tour_de2_115)
 (modules board_tour)
 (libraries base hardcaml quartzite quartzite_de2_115)
 (preprocess
  (pps ppx_hardcaml ppx_jane)))

(executable
 (name main)
 (modules main)
 (libraries board_tour_de2_115))
```

Library names are global in a dune workspace, so suffix the example with the board name.

The Makefile sets the project and target name, then relies on the shared targets in `examples/example.mk`:

```make
PROJECT := board_tour
TARGET  := examples/de2_115/board_tour/main.exe

include ../../example.mk
```

`make flash` writes to on-FPGA configuration flash on the DE10-Lite and to a serial flash device on the DE2-115, so a board whose text differs sets `FLASH_TARGET` as well, before the include line. Nothing else in an example's Makefile should vary.

### Good Practice for Example Designs:

Make each part of the board visibly do something distinct:

- every switch and every LED, e.g., LEDs mirroring switches, and a scanner across the whole LED bank to prove the width
- every key, e.g., each key lighting its own LED, and one freezing something
- every display, e.g., switches shown in hex, and a seconds counter
- every clock input, e.g., one blinker counted on each
- every peripheral you added

Don't use literal bit widths. After `open Board`, `num_leds`, `num_switches`, `num_keys` and `num_seven_segment` come from the board. Peripherals should also have their widths defined by the board (not as a magic number in the example design). The DE2-115 board tour's key parts:

```ocaml
module Board = Design.Make (Quartzite_de2_115.De2_115)
open Board

let blink ~domain =
  let half_second = Utilities.With_domain.strobe_hz ~domain ~hz:2.0 in
  reg_fb (Domain.reg_spec domain) ~enable:half_second ~width:1 ~f:( ~: )
;;

let create ?spec ?(other_specs = Quartzite_de2_115.Clocks.clocks) (i : Signal.t I.t) =
  let domain = primary_domain ?spec i in
  ...
  let heartbeats =
    [ blink ~domain
    ; blink
        ~domain:
          (Domain.create ~clock:i.other_clocks.clk2 ~clear:gnd ~spec:other_specs.clk2)
    ; blink
        ~domain:
          (Domain.create ~clock:i.other_clocks.clk3 ~clear:gnd ~spec:other_specs.clk3)
    ]
  in
  ...
```

### Its tests

Build at a slow clock, and pass the simulator the same clock:

```ocaml
let spec = { Board.primary_clock with frequency_hz = 100 }
let slow (clock : Quartzite.Clock.t) = { clock with frequency_hz = 100 }

let other_specs = Quartzite_de2_115.Clocks.map Quartzite_de2_115.Clocks.clocks ~f:slow

let start () =
  let sim = Sim.create_simple ~clock:spec (create ~spec ~other_specs) in
  Sim.release_reset sim;
  sim
;;
```

Then write a test per behaviour in [What the design should exercise](#what-the-design-should-exercise), asserting on meaning: characters on displays through `Sim.displays`, the board through `Sim.to_ascii`, a peripheral through `Sim.Physical.peripheral_outputs`.

### `main.ml` and message policy

```ocaml
open Board_tour_de2_115.Board_tour.Board

let message_policy =
  Message_policy.create
    [ Message_policy.allow
        13024
        ~because:"output pins stuck at VCC or GND: the header for the ones below"
    ; Message_policy.allow 13410 ~because:"HEX5, LEDG5 and LEDG4 are tied off ..."
    ; Message_policy.allow
        15714
        ~because:"incomplete I/O assignments: \"Missing drive strength and slew rate\" ..."
    ]
;;

let () =
  main_simple
    ~message_policy
    (Board_tour_de2_115.Board_tour.create ?spec:None ?other_specs:None)
;;
```

The policy holds only the permitted messages this design causes. `main` combines in `Message_policy.always_allowed` and the board's `message_policy`, so those (292013 and 169177 in the DE2-115 case) are not written here.
