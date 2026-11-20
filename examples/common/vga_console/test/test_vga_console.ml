open! Core

(* The frame [write_frame.exe] captured from the simulated board, read back as text by
   matching each 8x16 cell against the font. *)
let ppm = In_channel.read_all "frame_0000.ppm"
let header = "P6\n640 480\n255\n"
let lit ~x ~y = Char.to_int ppm.[String.length header + (3 * ((y * 640) + x))] > 0

let cell ~column ~row =
  String.init 16 ~f:(fun line ->
    Char.of_int_exn
      (List.fold (List.range 0 8) ~init:0 ~f:(fun byte bit ->
         (byte lsl 1) lor Bool.to_int (lit ~x:((column * 8) + bit) ~y:((row * 16) + line)))))
;;

let character ~column ~row =
  let pixels = cell ~column ~row in
  match
    Array.findi Quartzite_drivers.Font_8x16.glyphs ~f:(fun code glyph ->
      code >= 0x20 && String.equal glyph pixels)
  with
  | Some (code, _) -> Char.of_int_exn code
  | None -> if String.for_all pixels ~f:(Char.equal '\000') then ' ' else '?'
;;

let%expect_test "the greeting, read back off the screen" =
  print_s [%message (String.is_prefix ppm ~prefix:header : bool)];
  for row = 0 to 2 do
    printf
      "|%s|\n"
      (String.init 80 ~f:(fun column -> character ~column ~row) |> String.rstrip)
  done;
  [%expect
    {|
    ("String.is_prefix ppm ~prefix:header" true)
    |Hello from quartzite. Type into nios2-terminal and it appears here.|
    ||
    ||
    |}]
;;
