open! Core
open Hardcaml
open Pong
module Sim = Cyclesim.With_interface (Game.I) (Game.O)

(* The game on its own, one clock cycle a frame. *)
let start ?(level = 0) (start : Game.Start.t) =
  let sim = Sim.create (Game.create ~start) in
  let inputs : _ Game.I.t = Cyclesim.inputs sim in
  inputs.clear := Bits.vdd;
  Cyclesim.cycle sim;
  inputs.clear := Bits.gnd;
  inputs.frame := Bits.vdd;
  inputs.level := Bits.of_int ~width:2 level;
  sim
;;

let read sim =
  let o : _ Game.O.t = Cyclesim.outputs sim in
  Game.O.map o ~f:(fun port -> Bits.to_int !port)
;;

let hold sim ~up ~down =
  let inputs : _ Game.I.t = Cyclesim.inputs sim in
  inputs.up := Bits.of_bool up;
  inputs.down := Bits.of_bool down
;;

let show (o : int Game.O.t) =
  printf
    "ball (%3d, %3d)  player %3d  bot %3d  score %02x-%02x%s%s\n"
    o.ball_x
    o.ball_y
    o.player_y
    o.bot_y
    o.player_score
    o.bot_score
    (if o.serving = 1 then "  serving" else "")
    (if o.over = 1 then "  over" else "")
;;

(* Steps frames, printing the state after each, while [f] is true of it. Stops after
   [limit] frames. *)
let run ?(print = true) ?(limit = 1000) sim ~while_ =
  let rec loop n =
    let o = read sim in
    if print then show o;
    if n < limit && while_ o
    then (
      Cyclesim.cycle sim;
      loop (n + 1))
  in
  loop 0
;;

let frames sim n =
  for _ = 1 to n do
    Cyclesim.cycle sim
  done
;;

let moving = { Game.Start.serve with wait = 0 }

let%expect_test "the ball bounces off the bottom wall" =
  let sim =
    start { moving with ball_x = 300; ball_y = 460; slope = 4; towards_bot = true }
  in
  let count = ref 0 in
  run sim ~while_:(fun _ ->
    Int.incr count;
    !count <= 6);
  [%expect
    {|
    ball (300, 460)  player 208  bot 208  score 00-00
    ball (303, 464)  player 208  bot 208  score 00-00
    ball (306, 468)  player 208  bot 208  score 00-00
    ball (309, 472)  player 208  bot 208  score 00-00
    ball (312, 468)  player 208  bot 208  score 00-00
    ball (315, 464)  player 208  bot 208  score 00-00
    ball (318, 460)  player 208  bot 208  score 00-00
    |}]
;;

let%expect_test "the ball bounces off the top wall" =
  let sim = start { moving with ball_x = 300; ball_y = 9; slope = 4; down = false } in
  let count = ref 0 in
  run sim ~while_:(fun _ ->
    Int.incr count;
    !count <= 4);
  [%expect
    {|
    ball (300,   9)  player 208  bot 208  score 00-00
    ball (297,   5)  player 208  bot 208  score 00-00
    ball (294,   1)  player 208  bot 208  score 00-00
    ball (291,   0)  player 208  bot 208  score 00-00
    ball (288,   4)  player 208  bot 208  score 00-00
    |}]
;;

let%expect_test
    "a return off the player's paddle: faster, at an angle set by where it hit"
  =
  (* The player's paddle has its top at 208, so its eight sections start at 208, 216, ...
     264. The ball moves left at 4 a frame and down at 1. It reaches the paddle's face at
     x 24 on the third frame and is returned on the fourth, with its centre 7 below where
     it started. A centre below the paddle, with the ball still touching it, counts as
     the bottom section. *)
  let return_at ~ball_y =
    let sim =
      start { moving with ball_x = 36; ball_y; speed = 4; slope = 1; player_y = 208 }
    in
    frames sim 4;
    let at_hit = read sim in
    frames sim 1;
    let after = read sim in
    let centre = ball_y + 3 + (Game.ball_size / 2) in
    if after.ball_x > at_hit.ball_x
    then
      printf
        "centre %d, section %d: back at %d a frame, %+d a frame vertically\n"
        centre
        (Int.min 7 ((centre - 208) / 8))
        (after.ball_x - at_hit.ball_x)
        (after.ball_y - at_hit.ball_y)
    else printf "centre %d: below the paddle, missed\n" centre
  in
  List.iter [ 204; 212; 228; 236; 266; 270 ] ~f:(fun ball_y -> return_at ~ball_y);
  [%expect
    {|
    centre 211, section 0: back at 5 a frame, -4 a frame vertically
    centre 219, section 1: back at 5 a frame, -3 a frame vertically
    centre 235, section 3: back at 5 a frame, -1 a frame vertically
    centre 243, section 4: back at 5 a frame, +1 a frame vertically
    centre 273, section 7: back at 5 a frame, +4 a frame vertically
    centre 277: below the paddle, missed
    |}]
;;

let%expect_test "at level 3 the bot returns a slow ball" =
  let sim =
    start
      ~level:3
      { moving with ball_x = 316; ball_y = 60; slope = 3; towards_bot = true }
  in
  run sim ~print:false ~while_:(fun o -> o.ball_x < 600);
  show (read sim);
  (* It comes back towards the player. *)
  frames sim 30;
  show (read sim);
  [%expect
    {|
    ball (601, 345)  player 208  bot 314  score 00-00
    ball (500, 381)  player 208  bot 215  score 00-00
    |}]
;;

let%expect_test "at level 0 the bot misses a fast ball, and the player scores" =
  let sim =
    start
      ~level:0
      { moving with
        ball_x = 320
      ; ball_y = 40
      ; speed = 8
      ; slope = 1
      ; down = false
      ; towards_bot = true
      }
  in
  run sim ~print:false ~while_:(fun o -> o.ball_x < 600);
  run sim ~while_:(fun o -> o.player_score = 0);
  (* The serve after the point goes towards the bot, which lost it. *)
  frames sim 61;
  run sim ~limit:2 ~while_:(fun _ -> true);
  [%expect
    {|
    ball (600,   5)  player 208  bot 178  score 00-00
    ball (608,   4)  player 208  bot 176  score 00-00
    ball (616,   3)  player 208  bot 174  score 00-00
    ball (624,   2)  player 208  bot 172  score 00-00
    ball (632,   1)  player 208  bot 170  score 00-00
    ball (316, 236)  player 208  bot 168  score 01-00  serving
    ball (319, 238)  player 208  bot 208  score 01-00
    ball (322, 240)  player 208  bot 208  score 01-00
    ball (325, 242)  player 208  bot 208  score 01-00
    |}]
;;

let%expect_test "at level 3 a fast ball sent steeply into a corner beats the bot" =
  let sim =
    start
      ~level:3
      { moving with ball_x = 24; ball_y = 300; speed = 8; slope = 2; towards_bot = true }
  in
  (* The bot starts to follow at x 320, with 36 frames left in which it can move 144
     pixels. The ball ends 238 pixels below the bot's paddle. *)
  run sim ~print:false ~while_:(fun o -> o.ball_x < 608);
  show (read sim);
  run sim ~limit:3 ~while_:(fun o -> o.player_score = 0);
  [%expect
    {|
    ball (608, 446)  player 208  bot 352  score 00-00
    ball (608, 446)  player 208  bot 352  score 00-00
    ball (616, 448)  player 208  bot 356  score 00-00
    ball (624, 450)  player 208  bot 360  score 00-00
    ball (632, 452)  player 208  bot 364  score 00-00
    |}]
;;

let%expect_test "the player misses, the bot scores, and the serve comes to the player" =
  let sim = start { moving with ball_x = 100; ball_y = 400; speed = 5; player_y = 0 } in
  run sim ~while_:(fun o -> o.bot_score = 0);
  frames sim 61;
  run sim ~limit:2 ~while_:(fun _ -> true);
  [%expect
    {|
    ball (100, 400)  player   0  bot 208  score 00-00
    ball ( 95, 401)  player   0  bot 208  score 00-00
    ball ( 90, 402)  player   0  bot 208  score 00-00
    ball ( 85, 403)  player   0  bot 208  score 00-00
    ball ( 80, 404)  player   0  bot 208  score 00-00
    ball ( 75, 405)  player   0  bot 208  score 00-00
    ball ( 70, 406)  player   0  bot 208  score 00-00
    ball ( 65, 407)  player   0  bot 208  score 00-00
    ball ( 60, 408)  player   0  bot 208  score 00-00
    ball ( 55, 409)  player   0  bot 208  score 00-00
    ball ( 50, 410)  player   0  bot 208  score 00-00
    ball ( 45, 411)  player   0  bot 208  score 00-00
    ball ( 40, 412)  player   0  bot 208  score 00-00
    ball ( 35, 413)  player   0  bot 208  score 00-00
    ball ( 30, 414)  player   0  bot 208  score 00-00
    ball ( 25, 415)  player   0  bot 208  score 00-00
    ball ( 20, 416)  player   0  bot 208  score 00-00
    ball ( 15, 417)  player   0  bot 208  score 00-00
    ball ( 10, 418)  player   0  bot 208  score 00-00
    ball (  5, 419)  player   0  bot 208  score 00-00
    ball (  0, 420)  player   0  bot 208  score 00-00
    ball (316, 236)  player   0  bot 208  score 00-01  serving
    ball (313, 235)  player   0  bot 208  score 00-01
    ball (310, 234)  player   0  bot 208  score 00-01
    ball (307, 233)  player   0  bot 208  score 00-01
    |}]
;;

let%expect_test "the player's paddle moves 6 a frame and stops at the edges" =
  let sim = start Game.Start.serve in
  hold sim ~up:true ~down:false;
  frames sim 30;
  show (read sim);
  hold sim ~up:false ~down:true;
  frames sim 3;
  show (read sim);
  frames sim 100;
  show (read sim);
  [%expect
    {|
    ball (316, 236)  player  28  bot 208  score 00-00  serving
    ball (316, 236)  player  46  bot 208  score 00-00  serving
    ball ( 97, 309)  player 416  bot 208  score 00-00
    |}]
;;

let%expect_test "the first to 11 wins, and a key press starts a new game" =
  (* The player never moves, so the bot wins. *)
  let sim = start ~level:3 Game.Start.serve in
  run sim ~print:false ~limit:100_000 ~while_:(fun o -> o.over = 0);
  show (read sim);
  (* The game stays over until a key is pressed. *)
  frames sim 10;
  show (read sim);
  hold sim ~up:true ~down:false;
  frames sim 2;
  show (read sim);
  [%expect
    {|
    ball (316, 236)  player 208  bot 208  score 00-11  over
    ball (316, 236)  player 208  bot 208  score 00-11  over
    ball (316, 236)  player 196  bot 208  score 00-00  serving
    |}]
;;
