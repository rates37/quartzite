open! Core

(* The frame [write_frame.exe] captured from the simulated board. *)
let ppm = In_channel.read_all "frame_0000.ppm"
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
    "%-7s %s\n"
    what
    (List.map positions ~f:(fun (x, y) -> pixel ~x ~y) |> String.concat ~sep:" ")
;;

let%expect_test "one frame of colour bars, as a monitor sees it" =
  print_s [%message (String.is_prefix ppm ~prefix:header : bool)];
  show "bars" (List.init 8 ~f:(fun bar -> 40 + (bar * 80), 100));
  show "ramp" [ 1, 400; 100, 400; 320, 400; 638, 400 ];
  show "border" [ 0, 0; 639, 240; 638, 240; 320, 479; 320, 478 ];
  [%expect
    {|
    ("String.is_prefix ppm ~prefix:header" true)
    bars    ffffff ffff00 00ffff 00ff00 ff00ff ff0000 0000ff 000000
    ramp    000000 272727 7f7f7f fefefe
    border  ffffff ffffff 000000 ffffff 7f7f7f
    |}]
;;
