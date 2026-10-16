(* A text console on the DE10-Lite's VGA connector, fed from nios2-terminal over the JTAG
   cable. No CPU is involved. The other board's copy of this example differs only in the
   board it names.

   - On power-up, and each time KEY0 is pressed, a greeting appears on the screen
   - Every byte typed into the terminal appears on the screen. Enter starts a new line,
     backspace removes a character, and the screen scrolls up at the bottom
   - HEX1:HEX0 show the last byte received, in hex
   - LEDR0 is lit once the pixel clock's PLL has locked

   The screen is 80 columns by 30 rows at 640x480. Run 'make program', then
   'make terminal' (or 'quartzite terminal'), and type. *)

open! Base
open Hardcaml
open Signal
open Quartzite
module Board = Design.Make (Quartzite_de10_lite.De10_lite)
module Vga = Quartzite_de10_lite.Peripherals.Vga
module Text = Quartzite_drivers.Vga_text_mode
open Board

let timing = Quartzite_drivers.Vga.Timing.vga_640x480_60
let greeting = "Hello from quartzite. Type into nios2-terminal and it appears here.\r\n"

let create scope (i : Signal.t I.t) =
  let domain = primary_domain i in
  let spec = Domain.reg_spec domain in
  let pixel_clock =
    Quartzite_drivers.Vga.Pixel_clock.create
      (module Device.Pll)
      scope
      timing
      ~reference:domain
  in
  (* Nothing is sent back to the terminal. *)
  let uart = Jtag_uart.create scope domain ~tx:{ valid = gnd; value = zero 8 } in
  let ready = wire 1 in
  let started = reg spec vdd in
  let trigger = ~:started |: Utilities.With_domain.key_pressed ~domain i.buttons.:(0) in
  let hello = Jtag_uart.puts domain ~trigger ~ready greeting in
  (* A byte typed on the same cycle as a byte of the greeting is lost. *)
  let byte =
    { With_valid.valid = uart.rx.valid |: hello.valid
    ; value = mux2 hello.valid hello.value uart.rx.value
    }
  in
  let console = Text.Console.create domain timing ~byte in
  ready <== console.ready;
  let vga =
    Vga.Text_mode.create
      (module Device)
      scope
      pixel_clock
      ~write_clock:i.clock
      ~write:console.write
      ~scroll:console.scroll
  in
  let locked = ~:((Quartzite_drivers.Vga.Pixel_clock.domain pixel_clock).clear) in
  let last = reg spec ~enable:uart.rx.valid uart.rx.value in
  { empty_output with
    leds = uresize locked num_leds
  ; seven_segment =
      Displays.of_alist
        (module Signal)
        ~count:num_seven_segment
        [ 0, Seven_segment.display_hex ~digits:2 last ]
  }
  |> O.update_peripherals ~f:(fun p -> { p with vga })
;;
