(* test_seven_segment.ml *)
open! Core
open Hardcaml
module Seven_segment = Quartzite.Seven_segment

(* OCaml's Printf has no binary conversion: %b means bool, and %07b is rejected outright.
   So segment patterns get printed with [Bits.to_bstr], which is MSB first, i.e. segment g
   leftmost and segment a rightmost. *)

module I = struct
  type 'a t = { nibble : 'a [@bits 4] } [@@deriving hardcaml]
end

module O = struct
  type 'a t =
    { segments : 'a [@bits 7]
    ; dp : 'a
    }
  [@@deriving hardcaml]
end

(* [of_hex_nibble] builds a [Signal] rather than [Bits], so the only way to see what it
   decodes to is to actually run it. *)
let decoded_glyphs =
  lazy
    (let create (i : Signal.t I.t) =
       let { Seven_segment.segments; dp } = Seven_segment.of_hex_nibble i.nibble in
       { O.segments; dp }
     in
     let module Sim = Cyclesim.With_interface (I) (O) in
     let sim = Sim.create create in
     let inputs = Cyclesim.inputs sim in
     let outputs = Cyclesim.outputs sim in
     List.init 16 ~f:(fun value ->
       inputs.nibble := Bits.of_int ~width:4 value;
       Cyclesim.cycle sim;
       value, { Seven_segment.segments = !(outputs.segments); dp = !(outputs.dp) }))
;;

(* The same thing [Rtl_generator] drives onto the pins: decimal point as bit 7, segments
   below it, the whole lot inverted for common-anode wiring. *)
let physical_port ?(active_low = true) (glyph : Bits.t Seven_segment.t) =
  let port = Bits.concat_msb [ glyph.dp; glyph.segments ] in
  if active_low then Bits.( ~: ) port else port
;;

let%expect_test "the hex glyph table" =
  List.iter (force decoded_glyphs) ~f:(fun (value, glyph) ->
    printf "%X -> 0b%s\n" value (Bits.to_bstr glyph.segments));
  [%expect
    {|
    0 -> 0b0111111
    1 -> 0b0000110
    2 -> 0b1011011
    3 -> 0b1001111
    4 -> 0b1100110
    5 -> 0b1101101
    6 -> 0b1111101
    7 -> 0b0000111
    8 -> 0b1111111
    9 -> 0b1101111
    A -> 0b1110111
    B -> 0b1111100
    C -> 0b0111001
    D -> 0b1011110
    E -> 0b1111001
    F -> 0b1110001
    |}]
;;

let%expect_test "reference values from the working prototype" =
  (* 0 -> 0b0111111, 1 -> 0b0000110, 8 -> 0b1111111, F -> 0b1110001 *)
  let glyphs = force decoded_glyphs in
  List.iter
    [ 0x0, "0111111"; 0x1, "0000110"; 0x8, "1111111"; 0xF, "1110001" ]
    ~f:(fun (value, expected) ->
      let _, glyph = List.nth_exn glyphs value in
      let actual = Bits.to_bstr glyph.segments in
      printf
        "%X -> 0b%s  %s\n"
        value
        actual
        (if String.equal actual expected then "ok" else "EXPECTED 0b" ^ expected));
  [%expect
    {|
    0 -> 0b0111111  ok
    1 -> 0b0000110  ok
    8 -> 0b1111111  ok
    F -> 0b1110001  ok
    |}]
;;

let%expect_test "hex decoder round-trips through the physical encoding" =
  (* This is what [to_char] is for: asserting that the display reads '4' rather than
     that some bits have some value. It's the only real check on the common-anode
     inversion, since dropping the inversion makes every character below come back
     wrong. *)
  List.iter (force decoded_glyphs) ~f:(fun (value, glyph) ->
    let port = physical_port glyph in
    printf
      "%X -> port 0b%s -> %s\n"
      value
      (Bits.to_bstr port)
      (match Seven_segment.to_char port with
       | Some character -> Printf.sprintf "%C" character
       | None -> "unreadable"));
  [%expect
    {|
    0 -> port 0b11000000 -> '0'
    1 -> port 0b11111001 -> '1'
    2 -> port 0b10100100 -> '2'
    3 -> port 0b10110000 -> '3'
    4 -> port 0b10011001 -> '4'
    5 -> port 0b10010010 -> '5'
    6 -> port 0b10000010 -> '6'
    7 -> port 0b11111000 -> '7'
    8 -> port 0b10000000 -> '8'
    9 -> port 0b10010000 -> '9'
    A -> port 0b10001000 -> 'A'
    B -> port 0b10000011 -> 'b'
    C -> port 0b11000110 -> 'C'
    D -> port 0b10100001 -> 'd'
    E -> port 0b10000110 -> 'E'
    F -> port 0b10001110 -> 'F'
    |}]
;;

let%expect_test "[to_char] notices the wrong polarity" =
  (* Negative control. If [to_char] ignored [active_low], the round trip above would
     pass whether or not anything actually got inverted. *)
  let _, four = List.nth_exn (force decoded_glyphs) 4 in
  let port = physical_port four in
  print_s
    [%message
      ""
        ~read_as_active_low:(Seven_segment.to_char ~active_low:true port : char option)
        ~read_as_active_high:(Seven_segment.to_char ~active_low:false port : char option)];
  [%expect {| ((read_as_active_low (4)) (read_as_active_high ())) |}]
;;

let%expect_test "[none] and [all_blank]" =
  let blank = Seven_segment.none (module Bits) in
  printf "segments=0b%s dp=%s\n" (Bits.to_bstr blank.segments) (Bits.to_bstr blank.dp);
  printf
    "a dark display reads %s\n"
    (match Seven_segment.to_char (physical_port blank) with
     | Some character -> Printf.sprintf "%C" character
     | None -> "unreadable");
  let displays = Seven_segment.all_blank (module Bits) ~count:6 in
  printf "all_blank ~count:6 gives %d displays\n" (List.length displays);
  [%expect
    {|
    segments=0b0000000 dp=0
    a dark display reads ' '
    all_blank ~count:6 gives 6 displays
    |}]
;;

let%expect_test "[of_pattern] takes segment names, not a character" =
  let show pattern =
    let glyph = Seven_segment.of_pattern (module Bits) pattern in
    printf "%-8s -> 0b%s\n" (Printf.sprintf "%S" pattern) (Bits.to_bstr glyph.segments)
  in
  show "";
  show "adg";
  show "abcdefg";
  (* The same glyph the decoder gives for 1, written out by hand. *)
  show "bc";
  (match Seven_segment.of_pattern (module Bits) "h" with
   | _ -> print_endline "no error"
   | exception exn -> print_s [%sexp (exn : exn)]);
  [%expect
    {|
    ""       -> 0b0000000
    "adg"    -> 0b1001001
    "abcdefg" -> 0b1111111
    "bc"     -> 0b0000110
    ("Not a segment name" h (expected a..g))
    |}]
;;

let%expect_test "the decimal point" =
  let _, four = List.nth_exn (force decoded_glyphs) 4 in
  let show what glyph =
    let port = physical_port glyph in
    printf
      "%-12s port 0b%s -> reads %s, decimal point %s\n"
      what
      (Bits.to_bstr port)
      (match Seven_segment.to_char port with
       | Some c -> Printf.sprintf "%C" c
       | None -> "unreadable")
      (if Seven_segment.decimal_point_is_lit port then "on" else "off")
  in
  show "plain" four;
  show "with point" (Seven_segment.with_decimal_point four Bits.vdd);
  (* The point is a separate lamp, so lighting it must not change the character. *)
  show "blank" (Seven_segment.none (module Bits));
  show
    "blank + pt"
    (Seven_segment.with_decimal_point (Seven_segment.none (module Bits)) Bits.vdd);
  [%expect
    {|
    plain        port 0b10011001 -> reads '4', decimal point off
    with point   port 0b00011001 -> reads '4', decimal point on
    blank        port 0b11111111 -> reads ' ', decimal point off
    blank + pt   port 0b01111111 -> reads ' ', decimal point on
    |}]
;;
