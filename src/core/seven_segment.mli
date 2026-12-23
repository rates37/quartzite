open! Base
open Hardcaml

(** One seven-segment display.

    Decoding a digit into segments is the same on every board, so this is core code. Only
    the number of digits and the polarity are per board.

    Segments are numbered least significant bit first as [a, b, c, d, e, f, g], and are
    {b active high} here. The usual layout:

    {v
       aaa
      f   b
      f   b
       ggg
      e   c
      e   c
       ddd
    v}

    Nothing here handles common-anode/cathode wiring. [Rtl_generator] inverts the
    segments when [B.seven_segment_active_low]. *)

type 'a t =
  { segments : 'a [@bits 7]
  ; dp : 'a
    (** The decimal point. It is separate in the package, not one of the seven
        segments. Every constructor below leaves it off. Use [with_decimal_point] or set
        the field. *)
  }
[@@deriving sexp_of, hardcaml]

(** Every segment off. *)
val none : (module Comb.S with type t = 'a) -> 'a t

(** Decodes a 4-bit value into the glyph for 0 to 9 and A to F. *)
val of_hex_nibble : Signal.t -> Signal.t t

(** A constant glyph from the segments to light. [of_pattern (module Bits) "adg"] lights
    the top, bottom and middle bars. The argument is a list of segment names, not a
    character, and raises on anything outside 'a' to 'g'. *)
val of_pattern : (module Comb.S with type t = 'a) -> string -> 'a t

(** Decodes the character a display port is showing. Bits 0 to 6 are segments a to g. An
    8-bit port carries the decimal point in bit 7. A 7-bit port is a digit with no
    decimal point. Any other width raises. A dark display gives [' '], and a pattern
    matching no character gives [None]. Besides 0 to 9 and A to F it decodes ['r']
    (segments e and g) and ['-'] (segment g), so a test can read "Err" or "----".

    [active_low] covers the common-anode wiring on most DE-series boards. It is a
    parameter because display polarity is a board property.

    This exists for tests. Asserting that a display reads '4' checks the polarity
    inversion, which comparing bit patterns does not. *)
val to_char : ?active_low:bool -> Bits.t -> char option

(** [count] blank displays so a design can clear every digit without knowing how many the
    board has. *)
val all_blank : (module Comb.S with type t = 'a) -> count:int -> 'a t list

(** [digits] glyphs showing [value] in hexadecimal, least significant digit first,
    matching the order of the board's display list. [Displays.of_alist] places them.

    A digit place above the most significant digit of [value] reads zero, so 0x05 over
    four digits reads "0005".

    The input is hexadecimal. *)
val display_hex : digits:int -> Signal.t -> Signal.t t list

(** [digits] glyphs showing [value], unsigned, in decimal, least significant digit first,
    as [display_hex] orders them. A digit place above the most significant digit reads
    zero, so 5 over four digits reads "0005". A value of 10^[digits] or more reads as all
    nines, e.g., "9999" for 12345 over four digits.

    Combinational: the conversion is shift and add 3, one stage per bit of [value]. *)
val display_decimal : digits:int -> Signal.t -> Signal.t t list

(** Lights or clears the decimal point on a glyph:

    {[
      Seven_segment.with_decimal_point (Seven_segment.of_hex_nibble x) vdd
    ]}
    *)
val with_decimal_point : 'a t -> 'a -> 'a t

(** Whether the decimal point is lit, read from the same port [to_char] takes. [to_char]
    ignores that bit, since it does not affect the character. Raises on a 7-bit port, which
    belongs to a digit with no decimal point. *)
val decimal_point_is_lit : ?active_low:bool -> Bits.t -> bool
