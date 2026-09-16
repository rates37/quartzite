(* seven_segment.mli *)
open! Base
open Hardcaml

(** A single seven-segment display.

    This is shared code rather than board code. The DE10-Lite has six digits and the
    DE2-115 has eight, but decoding a digit into segments is the same either way.

    Segments are numbered LSB first as [a, b, c, d, e, f, g] and are {b active high}. The
    usual layout:

    {v
       aaa
      f   b
      f   b
       ggg
      e   c
      e   c
       ddd
    v}

    Nothing here knows about common-anode wiring. [Rtl_generator] does the inverting,
    since [seven_segment_active_low] is a per-board thing. *)

type 'a t =
  { segments : 'a [@bits 7]
  ; dp : 'a
    (** The decimal point, which is a separate lamp in the same package rather than one
          of the seven segments. Every constructor below leaves it off; light it with
          [with_decimal_point], or by updating the field directly. *)
  }
[@@deriving sexp_of, hardcaml]

(** All segments off. *)
val none : (module Comb.S with type t = 'a) -> 'a t

(** Decodes a 4-bit value into the glyph for 0-9 and A-F. *)
val of_hex_nibble : Signal.t -> Signal.t t

(** A constant glyph, described by which segments to light: [of_pattern (module Bits)
    "adg"] lights the top, bottom and middle bars.

    Takes a list of segment names, not a character to display, so anything outside
    'a'..'g' raises. *)
val of_pattern : (module Comb.S with type t = 'a) -> string -> 'a t

(** Works out which character a physical display port is showing. Bits 0 to 6 are
    segments a to g. An 8-bit port carries the decimal point in bit 7, which is ignored,
    and a 7-bit port is a digit with no decimal point. Any other width raises. A dark
    display gives [' '], and a pattern that doesn't spell anything gives [None].

    [active_low] matches the common-anode wiring on the DE-series boards, where driving a
    pin low lights the segment. It's a parameter rather than baked in because
    [Board_intf.S] treats display polarity as a per-board property.

    This is mainly here for tests. It lets one assert that the display reads '4' instead
    of comparing bit patterns, which is the only way to really check the inversion. *)
val to_char : ?active_low:bool -> Bits.t -> char option

(** [count] blank displays, so a design can clear every digit without knowing how many
    the board has. *)
val all_blank : (module Comb.S with type t = 'a) -> count:int -> 'a t list

(** [digits] glyphs showing [value] in hexadecimal, least significant digit first, in the
    order the board's display list is in. [Displays.of_alist] puts them somewhere.

    A digit past the top of [value] reads zero, so 0x05 across four digits reads "0005".

    Hexadecimal input because it uses no logic since each nibble indexes the glyph table
    directly. *)
val display_hex : digits:int -> Signal.t -> Signal.t t list

(** Lights or clears the decimal point on a glyph, e.g.

    {[
      Seven_segment.with_decimal_point (Seven_segment.of_hex_nibble x) vdd
    ]}

    A plain record update, kept here because it reads better in a pipeline and because
    otherwise it isn't obvious the decimal point is drivable. *)
val with_decimal_point : 'a t -> 'a -> 'a t

(** Whether the decimal point is lit, read off the same physical port [to_char] takes.
    [to_char] ignores that bit, since it says nothing about which character is shown.
    Raises on a 7-bit port, which belongs to a digit with no decimal point. *)
val decimal_point_is_lit : ?active_low:bool -> Bits.t -> bool
