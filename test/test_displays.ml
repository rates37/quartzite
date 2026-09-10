(* test_displays.ml *)
open! Core
open Hardcaml
open Quartzite

(* [display_hex] and [Displays.of_alist] build [Signal]s, so seeing what they show means
   running them. *)

module I = struct
  type 'a t = { value : 'a [@bits 16] } [@@deriving hardcaml]
end

let digits = 6

module O = struct
  type 'a t = { displays : 'a Seven_segment.t list [@length digits] }
  [@@deriving hardcaml]
end

let read create value =
  let module Sim = Cyclesim.With_interface (I) (O) in
  let sim = Sim.create (fun (i : Signal.t I.t) -> { O.displays = create i.value }) in
  let inputs = Cyclesim.inputs sim in
  let outputs = Cyclesim.outputs sim in
  inputs.value := Bits.of_int ~width:16 value;
  Cyclesim.cycle sim;
  (* Highest display leftmost, so HEX0 is the last character. *)
  List.rev_map outputs.displays ~f:(fun (glyph : Bits.t ref Seven_segment.t) ->
    match
      Seven_segment.to_char
        ~active_low:false
        (Bits.concat_msb [ !(glyph.dp); !(glyph.segments) ])
    with
    | Some character -> character
    | None -> '?')
  |> String.of_char_list
  (* Bracketed because ppx_expect trims leading whitespace, and a blank display is
     what these tests check. *)
  |> Printf.sprintf "[%s]"
;;

let%expect_test "[display_hex] puts the least significant digit first" =
  (* Placed at 0, so the string below reads with HEX0 on the right. *)
  let show value =
    printf
      "%04X -> %s\n"
      value
      (read
         (fun v ->
            Displays.of_alist
              (module Signal)
              ~count:digits
              [ 0, Seven_segment.display_hex ~digits:4 v ])
         value)
  in
  List.iter [ 0x0000; 0x0001; 0x1234; 0xBEEF; 0x000F ] ~f:show;
  [%expect
    {|
    0000 -> [  0000]
    0001 -> [  0001]
    1234 -> [  1234]
    BEEF -> [  bEEF]
    000F -> [  000F]
    |}]
;;

let%expect_test "a leading zero is a zero" =
  let show value =
    printf
      "%04X -> %s\n"
      value
      (read
         (fun v ->
            Displays.of_alist
              (module Signal)
              ~count:digits
              [ 0, Seven_segment.display_hex ~digits:4 v ])
         value)
  in
  List.iter [ 0x0000; 0x0005; 0x0042; 0x1000; 0xBEEF ] ~f:show;
  [%expect
    {|
    0000 -> [  0000]
    0005 -> [  0005]
    0042 -> [  0042]
    1000 -> [  1000]
    BEEF -> [  bEEF]
    |}]
;;

let%expect_test "digits past the top of the value read zero" =
  (* Four digits of an 8-bit value: the top two can only ever be zero. *)
  printf
    "%s\n"
    (read
       (fun v ->
          Displays.of_alist
            (module Signal)
            ~count:digits
            [ 0, Seven_segment.display_hex ~digits:4 (Signal.select v 7 0) ])
       0xFF42);
  (* Asking for two digits instead is how the other two displays go dark. *)
  printf
    "%s\n"
    (read
       (fun v ->
          Displays.of_alist
            (module Signal)
            ~count:digits
            [ 0, Seven_segment.display_hex ~digits:2 (Signal.select v 7 0) ])
       0xFF42);
  [%expect
    {|
    [  0042]
    [    42]
    |}]
;;

let%expect_test "asking for fewer digits than the value needs shows the low ones" =
  printf
    "%s\n"
    (read
       (fun v ->
          Displays.of_alist
            (module Signal)
            ~count:digits
            [ 0, Seven_segment.display_hex ~digits:2 v ])
       0xBEEF);
  [%expect {| [    EF] |}]
;;

let%expect_test "entries land where they are put, and the rest stay blank" =
  printf
    "%s\n"
    (read
       (fun v ->
          Displays.of_alist
            (module Signal)
            ~count:digits
            [ 0, Seven_segment.display_hex ~digits:2 v
            ; 4, Seven_segment.display_hex ~digits:2 (Signal.select v 15 8)
            ])
       0xAB12);
  [%expect {| [Ab  12] |}]
;;

let%expect_test "a later entry wins where two overlap" =
  printf
    "%s\n"
    (read
       (fun v ->
          Displays.of_alist
            (module Signal)
            ~count:digits
            [ 0, Seven_segment.display_hex ~digits:6 v
            ; 2, Seven_segment.display_hex ~digits:2 (Signal.of_int ~width:8 0xCD)
            ])
       0x1234);
  [%expect {| [00Cd34] |}]
;;

let%expect_test "an index off the end of the board names the count" =
  let attempt ~count ~index ~glyphs =
    match
      Displays.of_alist
        (module Bits)
        ~count
        [ index, List.init glyphs ~f:(fun _ -> Seven_segment.none (module Bits)) ]
    with
    | placed -> printf "placed, %d displays\n" (List.length placed)
    | exception exn -> print_s [%sexp (exn : exn)]
  in
  attempt ~count:6 ~index:4 ~glyphs:2;
  attempt ~count:6 ~index:5 ~glyphs:2;
  attempt ~count:6 ~index:6 ~glyphs:1;
  attempt ~count:6 ~index:(-1) ~glyphs:1;
  [%expect
    {|
    placed, 6 displays
    ("Display index is off the end of this board" (index 5) (glyphs 2)
     (board_has 6)
     (hint
      "indices count from HEX0, and [count] is the board's num_seven_segment"))
    ("Display index is off the end of this board" (index 6) (glyphs 1)
     (board_has 6)
     (hint
      "indices count from HEX0, and [count] is the board's num_seven_segment"))
    ("Display index is off the end of this board" (index -1) (glyphs 1)
     (board_has 6)
     (hint
      "indices count from HEX0, and [count] is the board's num_seven_segment"))
    |}]
;;
