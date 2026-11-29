# Seven-segment displays

## Description

The row of seven-segment digits / hex displays on the board, reached as `seven_segment` in the design's outputs. `Seven_segment` builds the glyph for one digit and `Displays` places digits on the row. A design needs to consider how the displays are wired. A 1 in a segment bit lights that segment, whatever level the pin needs (and inversion is handled by the board, not the design).

## Which boards support it:

| Board                               | Digits          | Decimal point |
| ----------------------------------- | --------------- | ------------- |
| [DE10-Lite](../boards/de10-lite.md) | 6, HEX0 to HEX5 | yes           |
| [DE2-115](../boards/de2-115.md)     | 8, HEX0 to HEX7 | no            |

`num_seven_segment` is the board's count.

## The smallest design

Displays are placed by index, counting from HEX0. Anything unnamed stays blank:

```ocaml
; seven_segment =
    Displays.of_alist
      (module Signal)
      ~count:num_seven_segment
      [ 0, Seven_segment.display_hex ~digits:2 counter
      ; 4, Seven_segment.display_hex ~digits:2 switches
      ]
```

That is the counter on HEX1:HEX0 and the switches on HEX5:HEX4, with HEX3:HEX2 dark/off. `display_hex` gives least significant digit first, the order the list is in, so a multi-digit number needs no splitting into nibbles. Every digit you ask for is lit, so `0x05` across four digits reads `0005` and the number of lit displays doesn't shift as the value changes.

Other glyphs:

|                                                  |                                                                       |
| ------------------------------------------------ | --------------------------------------------------------------------- |
| `Seven_segment.of_hex_nibble d`                  | one digit from a 4-bit signal                                         |
| `Seven_segment.of_pattern (module Signal) "adg"` | a constant glyph from segment names: top, bottom and middle bars here |
| `Seven_segment.none (module Signal)`             | every segment off                                                     |
| `Seven_segment.with_decimal_point glyph dp`      | the same glyph with the decimal point set                             |

Decimal is not provided as it needs a binary to BCD conversion, which is additional circuitry of its own, and that responsibility falls to the user.

## Simulating it:

`Sim.displays sim` reads every display back as a character, display 0 first, using `Seven_segment.to_char`. A blank display is `Some ' '`. Besides the hex digits it reads `'r'` (segments e and g) and `'-'` (segment g), so a test can read "Err". Any other pattern is `None`. `Sim.to_string` draws them in a row with the switches and LEDs. See [Testing](../user/testing.md).

## Compiling it

The board gives the display pins false paths. A display the design leaves dark still has its pins driven. Quartus reports those pins as stuck at a constant, warning 13410.

## Misc

`Seven_segment.t` is a record of `segments`, 7 bits for a to g, and `dp`. On a board with no decimal point, `dp` is not connected to anything (e.g., on the DE2-115). `Seven_segment.all_blank` gives a whole row of blank displays.
