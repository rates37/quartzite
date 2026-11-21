(* A pen that bounces round the VGA screen and leaves a trail in a framebuffer. It builds
   for any board with VGA.

   - The picture is a 160x120 framebuffer at 4 bits per pixel, shown 4x4 on a 640x480
     screen. The pen starts near the bottom left and moves diagonally
   - The pen moves on each frame tick from the framebuffer, so its speed is locked to the
     monitor's frame rate. The four lowest switches set the steps per frame, 1 to 16
   - The trail changes colour at each bounce off an edge, through 15 colours
   - A white crosshair marks the pen. It is a second layer, drawn over the framebuffer by
     [Vga.compose], so the framebuffer under it is never written
   - The first key clears the picture
   - The four rightmost displays count the bounces, in hex
   - LED 0 is lit once the pixel clock's PLL has locked *)

open! Base
open Hardcaml
open Signal
open Quartzite
module Vga = Target.Board.Peripherals.Vga
module Dac = Target.Board.Peripherals.Vga_config.Dac
module Board = Design.Make (Target.Board)
open Board

let timing = Quartzite_drivers.Vga.Timing.vga_640x480_60
let width = 160
let height = 120
let bpp = 4

(* The framebuffer's pixels are this many screen pixels on a side. *)
let scale = timing.h_visible / width
let start_x = 0
let start_y = 100

(* Colour 0 is the background. The trail takes 1 to 15 in turn. *)
let palette =
  [| 0x000000
   ; 0xff0000
   ; 0xff8000
   ; 0xffff00
   ; 0x80ff00
   ; 0x00ff00
   ; 0x00ff80
   ; 0x00ffff
   ; 0x0080ff
   ; 0x0000ff
   ; 0x8000ff
   ; 0xff00ff
   ; 0xff0080
   ; 0xff8080
   ; 0x80ff80
   ; 0x8080ff
  |]
;;

(* The pen, its trail and the clearing, on the design's clock. *)
module Pen = struct
  type t =
    { x : Signal.t
    ; y : Signal.t
    ; bounces : Signal.t
    ; write : Signal.t Quartzite_drivers.Vga_framebuffer.Write.t
    }

  let create domain ~frame_tick ~steps_per_frame ~clear_picture =
    let spec = Domain.reg_spec domain in
    let x_bits = num_bits_to_represent (width - 1) in
    let y_bits = num_bits_to_represent (height - 1) in
    let address_bits = address_bits_for (width * height) in
    let starting ~width:bits value =
      Reg_spec.override spec ~clear_to:(of_int ~width:bits value)
    in
    let x = Always.Variable.reg (starting ~width:x_bits start_x) ~width:x_bits in
    let y = Always.Variable.reg (starting ~width:y_bits start_y) ~width:y_bits in
    let left = Always.Variable.reg spec ~width:1 in
    let up = Always.Variable.reg spec ~width:1 in
    let colour = Always.Variable.reg (starting ~width:bpp 1) ~width:bpp in
    let bounces = Always.Variable.reg spec ~width:16 in
    let steps_left = Always.Variable.reg spec ~width:(Signal.width steps_per_frame) in
    let clearing = Always.Variable.reg spec ~width:1 in
    let clear_address = Always.Variable.reg spec ~width:address_bits in
    let write_enable = Always.Variable.wire ~default:gnd in
    let write_address = Always.Variable.wire ~default:(zero address_bits) in
    let write_data = Always.Variable.wire ~default:(zero bpp) in
    (* One axis of a step: the new position, and whether it bounced. At an edge the
       direction flips and the pen moves back the other way. *)
    let step position ~backwards ~last =
      let at_edge = mux2 backwards (position ==:. 0) (position ==:. last) in
      let backwards = mux2 at_edge ~:backwards backwards in
      at_edge, backwards, mux2 backwards (position -:. 1) (position +:. 1)
    in
    let x_edge, next_left, next_x =
      step x.value ~backwards:left.value ~last:(width - 1)
    in
    let y_edge, next_up, next_y = step y.value ~backwards:up.value ~last:(height - 1) in
    let bounced = x_edge |: y_edge in
    let next_colour =
      mux2 (colour.value ==:. (1 lsl bpp) - 1) (of_int ~width:bpp 1) (colour.value +:. 1)
    in
    let address_of ~x ~y =
      uresize (uresize y address_bits *: of_int ~width:address_bits width) address_bits
      +: uresize x address_bits
    in
    Always.(
      compile
        [ if_
            clear_picture
            [ clearing <-- vdd; clear_address <--. 0 ]
            [ if_
                clearing.value
                [ write_enable <-- vdd
                ; write_address <-- clear_address.value
                ; clear_address <-- clear_address.value +:. 1
                ; when_
                    (clear_address.value ==:. (width * height) - 1)
                    [ clearing <-- gnd ]
                ]
              @@ elif frame_tick [ steps_left <-- steps_per_frame ]
              @@ elif
                   (steps_left.value <>:. 0)
                   [ steps_left <-- steps_left.value -:. 1
                   ; x <-- next_x
                   ; y <-- next_y
                   ; left <-- next_left
                   ; up <-- next_up
                   ; write_enable <-- vdd
                   ; write_address <-- address_of ~x:next_x ~y:next_y
                   ; (* The pixel at a bounce is already the new colour. *)
                     write_data <-- mux2 bounced next_colour colour.value
                   ; when_
                       bounced
                       [ colour <-- next_colour; bounces <-- bounces.value +:. 1 ]
                   ]
                   []
            ]
        ]);
    { x = x.value
    ; y = y.value
    ; bounces = bounces.value
    ; write =
        { address = write_address.value
        ; data = write_data.value
        ; enable = write_enable.value
        }
    }
  ;;
end

(* A crosshair round the pen: two framebuffer pixels each way from it, leaving the pen's
   own pixel showing. Latency 0, since it is logic on [x] and [y].

   The pen's position is on the design's clock and this layer runs on the pixel clock. The
   pen moves only in the few cycles after a frame tick, which is at the start of the
   vertical blanking. The layer takes a copy at the first visible pixel, 45 lines later,
   when every bit has long been still, so the copy is never taken mid-change. *)
let crosshair pixel_clock (pen : Pen.t) =
  let spec = Domain.reg_spec (Quartzite_drivers.Vga.Pixel_clock.domain pixel_clock) in
  { Quartzite_drivers.Vga.Layer.latency = 0
  ; pixel =
      (fun ~x ~y ->
        let first_pixel = x ==:. 0 &: (y ==:. 0) in
        let shown_x = reg spec ~enable:first_pixel (uresize pen.x 9) in
        let shown_y = reg spec ~enable:first_pixel (uresize pen.y 9) in
        let column = uresize (drop_bottom x (Int.ceil_log2 scale)) 9 in
        let row = uresize (drop_bottom y (Int.ceil_log2 scale)) 9 in
        let near position shown =
          position +:. 2 >=: shown &: (position <=: shown +:. 2)
        in
        let on_column = column ==: shown_x in
        let on_row = row ==: shown_y in
        { colour = Vga.of_rgb24 0xffffff
        ; opaque =
            on_column
            &: near row shown_y
            |: (on_row &: near column shown_x)
            &: ~:(on_column &: on_row)
        })
  }
;;

let create scope (i : Signal.t I.t) =
  let domain = primary_domain i in
  let pixel_clock =
    Quartzite_drivers.Vga.Pixel_clock.create
      (module Device.Pll)
      scope
      timing
      ~reference:domain
  in
  let frame_tick = wire 1 in
  let pen =
    Pen.create
      domain
      ~frame_tick
      ~steps_per_frame:(uresize i.switches.:[3, 0] 5 +:. 1)
      ~clear_picture:(Utilities.With_domain.key_pressed ~domain i.buttons.:(0))
  in
  let { Vga.Framebuffer.Status.video = picture; frame_tick = tick; in_vertical_blank = _ }
    =
    Vga.Framebuffer.layer_with_status
      (module Device)
      pixel_clock
      ~write_clock:i.clock
      ~width
      ~height
      ~bpp
      ~palette:(Array.map palette ~f:Vga.of_rgb24)
      ~write:pen.write
    |> Or_error.ok_exn
  in
  frame_tick <== tick;
  let vga =
    Vga.of_layer
      pixel_clock
      (Vga.compose pixel_clock [ crosshair pixel_clock pen; picture ])
  in
  let locked = ~:((Quartzite_drivers.Vga.Pixel_clock.domain pixel_clock).clear) in
  { empty_output with
    leds = uresize locked num_leds
  ; seven_segment =
      Displays.of_alist
        (module Signal)
        ~count:num_seven_segment
        [ 0, Seven_segment.display_hex ~digits:4 pen.bounces ]
  }
  |> O.update_peripherals ~f:(fun p -> { p with vga })
;;
