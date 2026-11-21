open! Core

(* The frame [write_frame.exe] captured from the simulated board, during the first serve. *)
let ppm = In_channel.read_all "frame.ppm"
let header = "P6\n640 480\n255\n"

let pixel ~x ~y =
  let at = String.length header + (3 * ((y * 640) + x)) in
  Printf.sprintf
    "%02x%02x%02x"
    (Char.to_int ppm.[at])
    (Char.to_int ppm.[at + 1])
    (Char.to_int ppm.[at + 2])
;;

let show what positions =
  printf
    "%-14s %s\n"
    what
    (List.map positions ~f:(fun (x, y) -> pixel ~x ~y) |> String.concat ~sep:" ")
;;

let%expect_test "the court before the first serve" =
  print_s [%message (String.is_prefix ppm ~prefix:header : bool)];
  (* The ball is 8 pixels square, its corner at (316, 236). *)
  show "ball" [ 316, 236; 323, 243; 315, 236; 324, 236 ];
  (* Both paddles are 8 by 64, their tops at 208, at x 16 and 616. *)
  show "player paddle" [ 16, 208; 23, 271; 16, 207; 16, 272; 24, 240 ];
  show "bot paddle" [ 616, 208; 623, 271; 615, 240; 624, 240 ];
  (* The net is grey in dashes 16 lines long. *)
  show "net" [ 318, 0; 321, 15; 318, 16; 318, 32; 322, 0 ];
  print_string (In_channel.read_all "board.txt");
  [%expect
    {|
    ("String.is_prefix ppm ~prefix:header" true)
    ball           ffffff ffffff 000000 000000
    player paddle  ffffff ffffff 000000 000000 000000
    bot paddle     ffffff ffffff 000000 000000
    net            888888 888888 000000 888888 000000
    SW    ▼▼▼▼▼▼▼▼▼▼      LEDR  ○○○○○○○○○●
    KEY   [ ] [ ]         HEX   [ ][ ][0][0][0][0]
    |}]
;;
