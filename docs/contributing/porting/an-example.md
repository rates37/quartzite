# An example design

## The board tour

[`examples/common/board_tour/`](../../../examples/common/board_tour) is a design that uses the fixed parts of any board: switches, keys, LEDs and displays. It is the hardware test in [On the hardware](on-hardware.md), the model for users, and is simulated by `dune runtest`. Once the board is in the board list (see [Registering the board](the-board.md#registering-the-board)), it builds for the new board with nothing copied:

```bash
make -C examples/common/board_tour verilog BOARD=myboard
```

The same holds for every example in `examples/common/`. Each one names its board as `Design.Make (Target.Board)`, and its dune rule writes `target.ml` from `BOARD` through the board list:

```lisp
(rule
 (target target.ml)
 (action
  (with-stdout-to
   %{target}
   (run %{exe:../../../bin/boards/target_ml.exe} %{env:BOARD=de10_lite}))))
```

For `BOARD=myboard`, `target.ml` is `module Board = Quartzite_myboard.Myboard`, with the module path from the board's entry.

## What the design should exercise

The board tour reads every width from the board. After `open Board`, `num_leds`, `num_switches`, `num_keys` and `num_seven_segment` come from it:

- the LEDs mirror the switches with SW0 down, and run a scanner across the whole LED bank with SW0 up
- the two leftmost displays count seconds, and the displays from the rightmost show the switches in hex, as many digits as fit
- holding the first key freezes the scanner, and holding the second blanks the LEDs

Check each of these on the new board. A board with fewer than two keys, or with no displays, needs the board tour changed so it still runs there. Don't use literal bit widths.

An example for parts only this board has goes in `examples/myboard/<name>/`, and names the board directly, e.g., `Design.Make (Quartzite_myboard.Myboard)`. Make each part visibly do something distinct: every extra LED bank, every clock input (e.g., one blinker counted on each), and every peripheral you added.

## Its tests

The tests in `examples/common/board_tour/test/` run for the board in `BOARD` and print what that board shows, so their expected output is for the DE10-Lite. The tests that run the board tour on every board use a copy built for each board, in `test/examples/board_tour_<board>/`. Add one for the new board: copy another board's `dune` file and change the board id and the library name.

```lisp
(copy_files# ../../../examples/common/board_tour/board_tour.ml)

(library
 (name board_tour_myboard)
 (libraries base hardcaml quartzite quartzite_boards)
 (preprocess
  (pps ppx_hardcaml ppx_jane)))

(rule
 (with-stdout-to
  target.ml
  (run %{exe:../../../bin/boards/target_ml.exe} myboard)))
```

Then add the board to `test/test_shared_board_tour.ml`, which runs `Shared.board_tour` in simulation with the board's switch and display counts. Build the design at a slow clock, and pass the simulator the same clock:

```ocaml
let%expect_test "the Myboard board tour suite passes in simulation" =
  let module Sim = Board_sim.Make (Quartzite_myboard.Myboard) in
  let sim =
    Sim.create_simple
      ~clock:(slow Quartzite_myboard.Myboard.primary_clock)
      (Board_tour_myboard.Board_tour.create
         ~spec:(slow Quartzite_myboard.Myboard.primary_clock))
  in
  Sim.release_reset sim;
  Shared.board_tour
    (module Sim)
    sim
    ~num_switches:Quartzite_myboard.Myboard.num_switches
    ~num_seven_segment:Quartzite_myboard.Myboard.num_seven_segment;
  [%expect {| |}]
;;
```

## Message policy

The board tour's `main.ml` allows the messages the design causes on any board: 13024 and 13410, outputs tied to a constant. `main` combines in `Message_policy.always_allowed` and the board's own `message_policy`, so a message every design on the new board raises (on the DE2-115, 15714 and 169177) goes in the board's `message_policy`, not in the example.
