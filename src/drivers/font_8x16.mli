(** An 8x16 font for the 128 7-bit character codes. Generated at build time from
    [fonts/vga16.psf] by [tools/gen_font.ml].

    [glyphs.(code)] is 16 bytes, the top row first. The most significant bit of each byte
    is the leftmost pixel, and a set bit is the character's colour. Codes outside the range
    0x20 to 0x7E are blank. *)

(** 16. *)
val glyph_height : int

val glyphs : string array
