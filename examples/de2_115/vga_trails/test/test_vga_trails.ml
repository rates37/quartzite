open! Core

(* The frame [write_frame.exe] captured from the simulated board, at 16 steps per frame.
   Each framebuffer pixel is 4x4 screen pixels, and [cell] reads the screen pixel in the
   middle of one. *)
let ppm = In_channel.read_all "frame.ppm"
let header = "P6\n640 480\n255\n"

let cell ~column ~row =
  let x = (column * 4) + 1 in
  let y = (row * 4) + 1 in
  let at = String.length header + (3 * ((y * 640) + x)) in
  Printf.sprintf
    "%02x%02x%02x"
    (Char.to_int ppm.[at])
    (Char.to_int ppm.[at + 1])
    (Char.to_int ppm.[at + 2])
;;

let%expect_test "a trail that bounced once, and the crosshair on the pen" =
  print_s [%message (String.is_prefix ppm ~prefix:header : bool)];
  (* Up to the bottom edge at row 119, the pen moves down and right from (0, 100). *)
  print_endline
    (String.concat
       ~sep:" "
       (List.map
          [ 1, 101; 10, 110; 19, 119; 20, 118; 30, 108 ]
          ~f:(fun (column, row) -> cell ~column ~row)));
  print_endline (cell ~column:5 ~row:50);
  (* The white cells, which are the crosshair's: two each way from the pen, and not the
     pen's own cell. *)
  let white =
    List.concat_map (List.range 0 120) ~f:(fun row ->
      List.filter_map (List.range 0 160) ~f:(fun column ->
        Option.some_if (String.equal (cell ~column ~row) "ffffff") (column, row)))
  in
  print_s [%message (white : (int * int) list)];
  print_string (In_channel.read_all "board.txt");
  [%expect
    {|
    ("String.is_prefix ppm ~prefix:header" true)
    ff0000 ff0000 ff0000 ff8000 ff8000
    000000
    (white ((64 72) (64 73) (62 74) (63 74) (65 74) (66 74) (64 75) (64 76)))
    SW    ▼▼▼▼▼▼▼▼▼▼▼▼▼▼▲▲▲▲      LEDR  ○○○○○○○○○○○○○○○○○●
    KEY   [ ] [ ] [ ] [ ]         HEX   [ ][ ][ ][ ][0][0][0][1]
    |}]
;;
