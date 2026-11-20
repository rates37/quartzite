(* A text console on the board's VGA connector, fed from nios2-terminal over the JTAG
   cable. No CPU is involved. It builds for any board with VGA.

   - On power-up, and each time the first key is pressed, a greeting appears on the screen
   - Every byte typed into the terminal appears on the screen. Enter starts a new line,
     backspace removes a character, and the screen scrolls up at the bottom
   - The two rightmost displays show the last byte received, in hex
   - LED 0 is lit once the pixel clock's PLL has locked
   - The bottom row, where new lines appear once the screen is full, has a blue
     background. The text is one layer and the band another, drawn together by
     [Vga.compose]

   The screen is 80 columns by 30 rows at 640x480. Run 'make program', then
   'make terminal' (or 'quartzite terminal'), and type. *)

open! Base
open Hardcaml
open Signal
open Quartzite
module Vga = Target.Board.Peripherals.Vga
module Dac = Target.Board.Peripherals.Vga_config.Dac
module Board = Design.Make (Target.Board)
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
  let text =
    Vga.Text_mode.layer
      (module Device)
      scope
      pixel_clock
      ~write_clock:i.clock
      ~write:console.write
      ~scroll:console.scroll
  in
  (* The band is computed from the raster position alone, so its latency is 0.
     [Vga.compose] delays it to line up with the text. *)
  let bottom_row_top = timing.v_visible - (timing.v_visible / Text.rows timing) in
  let band =
    { Quartzite_drivers.Vga.Layer.latency = 0
    ; pixel =
        (fun ~x:_ ~y ->
          { colour =
              Vga.Rgb.Of_signal.mux2
                (y >=:. bottom_row_top &: (y <:. timing.v_visible))
                (Vga.of_rgb24 0x0000aa)
                (Vga.of_rgb24 0x000000)
          ; opaque = vdd
          })
    }
  in
  let vga = Vga.of_layer pixel_clock (Vga.compose pixel_clock [ text; band ]) in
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
