open! Base
open Hardcaml

type 'a t =
  { segments : 'a [@bits 7]
  ; dp : 'a
  }
[@@deriving sexp_of, hardcaml]

let segment_index = function
  | 'a' -> 0
  | 'b' -> 1
  | 'c' -> 2
  | 'd' -> 3
  | 'e' -> 4
  | 'f' -> 5
  | 'g' -> 6
  | other -> raise_s [%message "Not a segment name" ~_:(other : char) ~expected:"a..g"]
;;

let bits_of_pattern pattern =
  String.fold pattern ~init:0 ~f:(fun acc segment ->
    acc lor (1 lsl segment_index segment))
;;

(* Each symbol is the list of segments it lights. *)
let glyphs =
  [ '0', "abcdef"
  ; '1', "bc"
  ; '2', "abdeg"
  ; '3', "abcdg"
  ; '4', "bcfg"
  ; '5', "acdfg"
  ; '6', "acdefg"
  ; '7', "abc"
  ; '8', "abcdefg"
  ; '9', "abcdfg"
  ; 'A', "abcefg"
  ; 'b', "cdefg"
  ; 'C', "adef"
  ; 'd', "bcdeg"
  ; 'E', "adefg"
  ; 'F', "aefg"
  ]
;;

let hex_digits = List.map glyphs ~f:(fun (_, pattern) -> bits_of_pattern pattern)

(* Characters [to_char] decodes besides the hex digits, kept apart because [hex_digits] is
   indexed by nibble. *)
let other_glyphs = [ 'r', "eg"; '-', "g" ]

let of_pattern (type a) (module Comb : Comb.S with type t = a) pattern : a t =
  { segments = Comb.of_int ~width:7 (bits_of_pattern pattern); dp = Comb.gnd }
;;

let none (type a) (module Comb : Comb.S with type t = a) : a t =
  { segments = Comb.zero 7; dp = Comb.gnd }
;;

let all_blank comb ~count = List.init count ~f:(fun _ -> none comb)
let with_decimal_point t dp = { t with dp }

let of_hex_nibble nibble =
  if Signal.width nibble <> 4
  then
    raise_s
      [%message "[of_hex_nibble] takes a 4-bit value" ~width:(Signal.width nibble : int)];
  { segments = Signal.mux nibble (List.map hex_digits ~f:(Signal.of_int ~width:7))
  ; dp = Signal.gnd
  }
;;

let display_hex ~digits value =
  if digits < 1
  then raise_s [%message "[display_hex] needs at least one digit" ~_:(digits : int)];
  let total = digits * 4 in
  let width = Signal.width value in
  let padded =
    if width >= total
    then Signal.select value (total - 1) 0
    else Signal.uresize value total
  in
  List.init digits ~f:(fun index ->
    of_hex_nibble (Signal.select padded ((index * 4) + 3) (index * 4)))
;;

(* Binary to BCD by shift and add 3: before each bit shifts in, every digit of 5 or more
   gains 3, so it carries into the next digit when doubled. *)
let to_bcd value ~digits =
  let open Signal in
  let bits = width value in
  (* Enough digits for every value of [bits]: 2^bits < 10^n. *)
  let all_digits =
    let rec count n limit =
      if limit > Int.pow 2 bits then n else count (n + 1) (limit * 10)
    in
    Int.max digits (count 1 10)
  in
  let adjust bcd =
    List.init all_digits ~f:(fun index ->
      let digit = select bcd ((index * 4) + 3) (index * 4) in
      mux2 (digit >=:. 5) (digit +:. 3) digit)
    |> List.rev
    |> concat_msb
  in
  let bcd =
    List.fold
      (List.init bits ~f:(fun index -> bit value (bits - 1 - index)))
      ~init:(zero (all_digits * 4))
      ~f:(fun bcd next -> select (adjust bcd) ((all_digits * 4) - 2) 0 @: next)
  in
  List.init digits ~f:(fun index -> select bcd ((index * 4) + 3) (index * 4))
;;

let display_decimal ~digits value =
  if digits < 1
  then raise_s [%message "[display_decimal] needs at least one digit" ~_:(digits : int)];
  let open Signal in
  let nines = List.init digits ~f:(fun _ -> of_int ~width:4 9) in
  let digits_of_value = to_bcd value ~digits in
  let shown =
    (* Only a value as wide as 10^digits needs the check. *)
    if Int.pow 2 (width value) <= Int.pow 10 digits
    then digits_of_value
    else (
      let too_big = value >=: of_int ~width:(width value) (Int.pow 10 digits) in
      List.map2_exn digits_of_value nines ~f:(fun digit nine -> mux2 too_big nine digit))
  in
  List.map shown ~f:of_hex_nibble
;;

let lit_segments ?(active_low = true) port =
  if Bits.width port <> 7 && Bits.width port <> 8
  then
    raise_s
      [%message
        "A display port is 7 bits, or 8 with a decimal point"
          ~width:(Bits.width port : int)];
  if active_low then Bits.( ~: ) port else port
;;

let decimal_point_is_lit ?active_low port =
  if Bits.width port <> 8
  then
    raise_s
      [%message
        "[decimal_point_is_lit] takes an 8-bit port, and this one has no decimal point"
          ~width:(Bits.width port : int)];
  Bits.to_int (Bits.select (lit_segments ?active_low port) 7 7) = 1
;;

let to_char ?active_low port =
  let lit = lit_segments ?active_low port in
  (* Bit 7 (if present) is the decimal point and doesn't affect the character. *)
  let segments = Bits.to_int (Bits.select lit 6 0) in
  if segments = 0
  then Some ' '
  else
    List.find_map (glyphs @ other_glyphs) ~f:(fun (character, pattern) ->
      Option.some_if (bits_of_pattern pattern = segments) character)
;;
