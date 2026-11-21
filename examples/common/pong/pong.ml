(* Pong on the VGA monitor, one player against a bot built in hardware. It builds for any
   board with VGA, at least two switches, two keys and four displays.

   - The player's paddle is on the left. Hold the first key to move it down and the second
     to move it up
   - The bot's paddle is on the right. It follows the ball, but only once the ball crosses
     its sight line on the way towards it, and only at its top speed. The two lowest
     switches set the level, 0 to 3. A higher level moves the bot's sight line further
     out and makes the bot faster. Level 3 can still be beaten, with a fast ball sent
     steeply into a corner
   - Where the ball meets a paddle sets the angle of the return: near the middle it comes
     back shallow, near an end it comes back steep
   - The ball starts each point at 3 pixels a frame, and each return adds one, up to 8
   - After a point the ball waits a second in the middle, and is then served towards the
     side that lost the point
   - The four rightmost displays show the score, the player's on the left and the bot's on
     the right
   - The first side to 11 wins. The ball disappears and the score stays. Press either key
     for a new game
   - LED 0 is lit once the pixel clock's PLL has locked

   Everything runs on the pixel clock. The game moves on once a frame, on the first line of
   the vertical blanking, so the picture never shows the ball half way through a move. The
   picture is drawn from the raster position, with no framebuffer: each pixel is lit or
   not by comparing [x] and [y] with the positions of the ball and paddles. *)

open! Base
open Hardcaml
open Signal
open Quartzite
module Vga = Target.Board.Peripherals.Vga
module Dac = Target.Board.Peripherals.Vga_config.Dac
module Board = Design.Make (Target.Board)
open Board

let timing = Quartzite_drivers.Vga.Timing.vga_640x480_60

let () =
  if num_switches < 2 || num_keys < 2 || num_seven_segment < 4
  then
    raise_s
      [%message
        "Pong needs two switches, two keys and four displays"
          (num_switches : int)
          (num_keys : int)
          (num_seven_segment : int)]
;;

(* The state of the game and its rules, moved on once each time [frame] is high. *)
module Game = struct
  (* Positions are in screen pixels. A position is the top left corner. *)
  let bits = 10
  let screen_width = timing.h_visible
  let screen_height = timing.v_visible
  let ball_size = 8
  let paddle_width = 8
  let paddle_height = 64
  let player_x = 16
  let bot_x = screen_width - player_x - paddle_width

  (* The ball's left edge when it touches the face of each paddle. *)
  let player_face = player_x + paddle_width
  let bot_face = bot_x - ball_size
  let lowest_paddle = screen_height - paddle_height
  let lowest_ball = screen_height - ball_size
  let player_step = 6
  let serve_speed = 3
  let top_speed = 8
  let serve_frames = 60
  let winning_score = 11

  (* For each level, the bot's speed in pixels a frame, and the ball's left edge at which
     the bot starts to follow it. *)
  let bot_speeds = [ 2; 3; 4; 4 ]
  let sight_lines = [ 480; 400; 360; 320 ]

  module I = struct
    type 'a t =
      { clock : 'a
      ; clear : 'a
      ; frame : 'a
      ; up : 'a
      ; down : 'a
      ; level : 'a [@bits 2]
      }
    [@@deriving hardcaml]
  end

  module O = struct
    type 'a t =
      { ball_x : 'a [@bits bits]
      ; ball_y : 'a [@bits bits]
      ; player_y : 'a [@bits bits]
      ; bot_y : 'a [@bits bits]
      ; player_score : 'a [@bits 8] (** Two decimal digits. *)
      ; bot_score : 'a [@bits 8]
      ; serving : 'a
      ; over : 'a
      }
    [@@deriving hardcaml]
  end

  (* The state the clear leaves the game in. [slope] is the ball's vertical speed in
     pixels a frame, 1 to 4. [wait] is the frames before the ball moves. *)
  module Start = struct
    type t =
      { ball_x : int
      ; ball_y : int
      ; speed : int
      ; slope : int
      ; towards_bot : bool
      ; down : bool
      ; player_y : int
      ; bot_y : int
      ; wait : int
      }

    let centre_x = (screen_width - ball_size) / 2
    let centre_y = (screen_height - ball_size) / 2
    let centre_paddle = (screen_height - paddle_height) / 2

    let serve =
      { ball_x = centre_x
      ; ball_y = centre_y
      ; speed = serve_speed
      ; slope = 1
      ; towards_bot = false
      ; down = true
      ; player_y = centre_paddle
      ; bot_y = centre_paddle
      ; wait = serve_frames
      }
    ;;
  end

  (* Adds one to two decimal digits, as in the reaction timer. 99 becomes 00. *)
  let decimal_increment value =
    let low = value.:[3, 0] in
    let high = value.:[7, 4] in
    let low_at_nine = low ==:. 9 in
    let next_high = mux2 (high ==:. 9) (zero 4) (high +:. 1) in
    mux2 low_at_nine (next_high @: zero 4) (high @: (low +:. 1))
  ;;

  let to_decimal n = ((n / 10) lsl 4) lor (n % 10)

  (* Whether the ball at [ball_y] overlaps a paddle whose top is at [paddle_y]. *)
  let overlaps ~ball_y ~paddle_y =
    ball_y +:. ball_size >: paddle_y &: (ball_y <: paddle_y +:. paddle_height)
  ;;

  (* The return off a paddle. The paddle is cut into eight sections of eight pixels, and
     the section that the ball's centre is in sets the angle. The top four send the ball
     up, at slopes 4, 3, 2 and 1 from the top. The bottom four send it down, at 1, 2, 3
     and 4. A ball whose centre is above or below the paddle counts as the end section. *)
  let return_angle ~ball_y ~paddle_y =
    let centre = ball_y +:. (ball_size / 2) in
    let section =
      List.init 7 ~f:(fun k -> uresize (centre >=: paddle_y +:. (8 * (k + 1))) 3)
      |> List.reduce_exn ~f:( +: )
    in
    let down = section >=:. 4 in
    let slope = mux2 down (section -:. 3) (of_int ~width:3 4 -: section) in
    down, slope
  ;;

  (* The top of a paddle centred on [centre], kept on the screen. *)
  let paddle_top_for ~centre =
    let half = paddle_height / 2 in
    mux2
      (centre <:. half)
      (zero bits)
      (mux2
         (centre >:. lowest_paddle + half)
         (of_int ~width:bits lowest_paddle)
         (centre -:. half))
  ;;

  (* [position] moved by up to [step] towards [target], stopping on it. *)
  let towards ~position ~target ~step =
    let step = uresize step bits in
    mux2
      (target >: position)
      (mux2 (target -: position <: step) target (position +: step))
      (mux2 (position -: target <: step) target (position -: step))
  ;;

  let create ?(start = Start.serve) (i : Signal.t I.t) =
    let open Always in
    let spec = Reg_spec.create () ~clock:i.clock ~clear:i.clear in
    let register ~width value =
      Variable.reg (Reg_spec.override spec ~clear_to:(of_int ~width value)) ~width
    in
    let flag value = register ~width:1 (Bool.to_int value) in
    let ball_x = register ~width:bits start.ball_x in
    let ball_y = register ~width:bits start.ball_y in
    let speed = register ~width:4 start.speed in
    let slope = register ~width:3 start.slope in
    let right = flag start.towards_bot in
    let down = flag start.down in
    let player_y = register ~width:bits start.player_y in
    let bot_y = register ~width:bits start.bot_y in
    let wait = register ~width:6 start.wait in
    let player_score = Variable.reg spec ~width:8 in
    let bot_score = Variable.reg spec ~width:8 in
    let over = Variable.reg spec ~width:1 in
    (* Counts frames. Its two lowest bits pick the slope and direction of each serve, so
       serves vary with how long the point took. *)
    let frames = reg_fb spec ~enable:i.frame ~width:8 ~f:(fun n -> n +:. 1) in
    (* The keys as they were on the last frame, so a new game starts on a press and not
       on a key held through the last point. *)
    let keys = i.up |: i.down in
    let keys_before = reg spec ~enable:i.frame keys in
    let new_game = over.value &: keys &: ~:keys_before in
    let moving = wait.value ==:. 0 &: ~:(over.value) in
    let speed_10 = uresize speed.value bits in
    let slope_10 = uresize slope.value bits in
    (* The player's paddle. *)
    let player_moved =
      mux2
        (i.down &: ~:(i.up))
        (mux2
           (player_y.value >=:. lowest_paddle - player_step)
           (of_int ~width:bits lowest_paddle)
           (player_y.value +:. player_step))
        (mux2
           (i.up &: ~:(i.down))
           (mux2
              (player_y.value <:. player_step)
              (zero bits)
              (player_y.value -:. player_step))
           player_y.value)
    in
    (* The bot's paddle follows the ball's centre once the ball is past the sight line on
       its way towards the bot, and goes back to the middle otherwise. *)
    let bot_moved =
      let sight_line = mux i.level (List.map sight_lines ~f:(of_int ~width:bits)) in
      let bot_speed = mux i.level (List.map bot_speeds ~f:(of_int ~width:bits)) in
      let follows = right.value &: moving &: (ball_x.value >=: sight_line) in
      let target =
        mux2
          follows
          (paddle_top_for ~centre:(ball_y.value +:. (ball_size / 2)))
          (of_int ~width:bits Start.centre_paddle)
      in
      towards ~position:bot_y.value ~target ~step:bot_speed
    in
    (* The ball's vertical move, with a bounce off the top and bottom walls. *)
    let vertical =
      if_
        down.value
        [ if_
            (ball_y.value +: slope_10 >=:. lowest_ball)
            [ ball_y <--. lowest_ball; down <-- gnd ]
            [ ball_y <-- ball_y.value +: slope_10 ]
        ]
        [ if_
            (ball_y.value <=: slope_10)
            [ ball_y <--. 0; down <-- vdd ]
            [ ball_y <-- ball_y.value -: slope_10 ]
        ]
    in
    let return_off ~paddle_y ~face ~towards_bot =
      let angle_down, angle = return_angle ~ball_y:ball_y.value ~paddle_y in
      [ ball_x <--. face
      ; right <-- towards_bot
      ; speed <-- mux2 (speed.value ==:. top_speed) speed.value (speed.value +:. 1)
      ; slope <-- angle
      ; down <-- angle_down
      ]
    in
    (* A point. The serve goes towards the side that lost it. *)
    let point ~(score : Variable.t) ~towards_bot =
      let next_score = decimal_increment score.value in
      [ score <-- next_score
      ; when_ (next_score ==:. to_decimal winning_score) [ over <-- vdd ]
      ; ball_x <--. Start.centre_x
      ; ball_y <--. Start.centre_y
      ; speed <--. serve_speed
      ; slope <-- uresize frames.:(0) 3 +:. 1
      ; down <-- frames.:(1)
      ; right <-- towards_bot
      ; wait <--. serve_frames
      ]
    in
    let horizontal =
      if_
        right.value
        [ if_
            (ball_x.value
             <=:. bot_face
             &: (ball_x.value +: speed_10 >:. bot_face)
             &: overlaps ~ball_y:ball_y.value ~paddle_y:bot_y.value)
            (return_off ~paddle_y:bot_y.value ~face:bot_face ~towards_bot:gnd)
          @@ elif
               (ball_x.value +: speed_10 >:. screen_width - ball_size)
               (point ~score:player_score ~towards_bot:vdd)
               [ ball_x <-- ball_x.value +: speed_10 ]
        ]
        [ if_
            (ball_x.value
             >=:. player_face
             &: (ball_x.value <: speed_10 +:. player_face)
             &: overlaps ~ball_y:ball_y.value ~paddle_y:player_y.value)
            (return_off ~paddle_y:player_y.value ~face:player_face ~towards_bot:vdd)
          @@ elif
               (ball_x.value <: speed_10)
               (point ~score:bot_score ~towards_bot:gnd)
               [ ball_x <-- ball_x.value -: speed_10 ]
        ]
    in
    compile
      [ when_
          i.frame
          [ player_y <-- player_moved
          ; bot_y <-- bot_moved
          ; if_
              new_game
              [ player_score <--. 0
              ; bot_score <--. 0
              ; over <-- gnd
              ; wait <--. serve_frames
              ]
            @@ elif
                 (wait.value <>:. 0)
                 [ wait <-- wait.value -:. 1 ]
                 (* The vertical move comes first, so a return's angle overrides a
                    bounce off a wall in the same frame. *)
                 [ when_ moving [ vertical; horizontal ] ]
          ]
      ];
    { O.ball_x = ball_x.value
    ; ball_y = ball_y.value
    ; player_y = player_y.value
    ; bot_y = bot_y.value
    ; player_score = player_score.value
    ; bot_score = bot_score.value
    ; serving = wait.value <>:. 0 &: ~:(over.value)
    ; over = over.value
    }
  ;;
end

(* The picture: a dashed net down the middle, the two paddles and the ball, on black. The
   ball is hidden once the game is over. *)
let picture (game : Signal.t Game.O.t) ~x ~y =
  let x = uresize x Game.bits in
  let y = uresize y Game.bits in
  let inside ~left ~top ~width ~height =
    x >=: left &: (x <: left +:. width) &: (y >=: top) &: (y <: top +:. height)
  in
  let paddle ~left ~top =
    inside
      ~left:(of_int ~width:Game.bits left)
      ~top
      ~width:Game.paddle_width
      ~height:Game.paddle_height
  in
  let ball =
    inside ~left:game.ball_x ~top:game.ball_y ~width:Game.ball_size ~height:Game.ball_size
    &: ~:(game.over)
  in
  let net = x >=:. 318 &: (x <=:. 321) &: ~:(y.:(4)) in
  let white =
    ball
    |: paddle ~left:Game.player_x ~top:game.player_y
    |: paddle ~left:Game.bot_x ~top:game.bot_y
  in
  Vga.Rgb.Of_signal.mux2
    white
    (Vga.of_rgb24 0xffffff)
    (Vga.Rgb.Of_signal.mux2 net (Vga.of_rgb24 0x808080) (Vga.of_rgb24 0x000000))
;;

let create scope (i : Signal.t I.t) =
  let pixel_clock =
    Quartzite_drivers.Vga.Pixel_clock.create
      (module Device.Pll)
      scope
      timing
      ~reference:(primary_domain i)
  in
  let pixel_domain = Quartzite_drivers.Vga.Pixel_clock.domain pixel_clock in
  (* The keys and switches are not on any clock, so each passes through a synchronizer
     into the pixel clock's domain. The game reads them once a frame, so a key needs no
     debounce: a bounce lasts a few milliseconds, well under a frame. *)
  let sync signal =
    Utilities.With_domain.synchronizer
      (module Device.Attribute)
      ~domain:pixel_domain
      signal
  in
  let frame = wire 1 in
  let game =
    Game.create
      { clock = pixel_domain.clock
      ; clear = pixel_domain.clear
      ; frame
      ; down = sync i.buttons.:(0)
      ; up = sync i.buttons.:(1)
      ; level = sync i.switches.:(1) @: sync i.switches.:(0)
      }
  in
  let vga =
    Vga.create pixel_clock ~pixel:(fun ~x ~y ->
      (* The first pixel of the first line below the visible area. *)
      frame <== (x ==:. 0 &: (y ==:. timing.v_visible));
      picture game ~x ~y)
  in
  let score value = Seven_segment.display_hex ~digits:2 value in
  { empty_output with
    leds = uresize ~:(pixel_domain.clear) num_leds
  ; seven_segment =
      Displays.of_alist
        (module Signal)
        ~count:num_seven_segment
        [ 0, score game.bot_score; 2, score game.player_score ]
  }
  |> O.update_peripherals ~f:(fun p -> { p with vga })
;;
