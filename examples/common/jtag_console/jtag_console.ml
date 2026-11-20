(* A console over the JTAG cable, with no CPU.

   - On power-up, and each time the first key is pressed, it sends a greeting.
   - Every byte typed into the terminal is echoed back, with Enter as a new line.
   - The two rightmost displays show the last byte received, in hex. The first eight LEDs
     show it in binary.

   Run 'make program', then 'make terminal' (or 'quartzite terminal'). *)

open! Base
open Hardcaml
open Signal
open Quartzite
module Board = Design.Make (Target.Board)
open Board

let greeting = "Hello from the FPGA! Type something and it comes back.\r\n"

let create scope (i : Signal.t I.t) =
  let domain = primary_domain i in
  let spec = Domain.reg_spec domain in
  (* One cycle after reset, and on each press of the first key. *)
  let started = reg spec vdd in
  let trigger = ~:started |: Utilities.With_domain.key_pressed ~domain i.buttons.:(0) in
  let tx = { With_valid.valid = wire 1; value = wire 8 } in
  let uart = Jtag_uart.create scope domain ~tx in
  let hello = Jtag_uart.puts domain ~trigger ~ready:uart.tx_ready greeting in
  (* nios2-terminal sends Enter as a carriage return alone, which returns the cursor
     to the start of the line. A line feed follows each echoed carriage return, so the
     next line starts below. *)
  let carriage_return = uart.rx.valid &: (uart.rx.value ==:. Char.to_int '\r') in
  let line_feed_due = wire 1 in
  (* The greeting goes first, then a due line feed, then the echo. A byte received while
     an earlier one is being sent is not echoed. *)
  let send_line_feed = line_feed_due &: ~:(hello.valid) in
  line_feed_due
  <== reg_fb spec ~width:1 ~f:(fun due ->
    mux2 carriage_return vdd (mux2 (send_line_feed &: uart.tx_ready) gnd due));
  tx.valid <== (hello.valid |: send_line_feed |: uart.rx.valid);
  tx.value
  <== priority_select_with_default
        [ { valid = hello.valid; value = hello.value }
        ; { valid = send_line_feed; value = of_int ~width:8 (Char.to_int '\n') }
        ]
        ~default:uart.rx.value;
  let last = reg spec ~enable:uart.rx.valid uart.rx.value in
  { empty_output with
    leds = uresize last num_leds
  ; seven_segment =
      Displays.of_alist
        (module Signal)
        ~count:num_seven_segment
        [ 0, Seven_segment.display_hex ~digits:2 last ]
  }
;;
