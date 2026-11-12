# Documenting it

## Documentation

A port is not finished until a prospective new user can find the board and use it. Make sure to add a board page: `docs/boards/<board>.md`, from the template below, and a row for it in `docs/boards/README.md`

Then check the pages that list boards or examples:

- [Host communication](../../guides/host-communication.md) and [Hardware-in-the-loop tests](../../guides/hardware-in-the-loop.md): the boards each example and the `@hardware` run cover
- [Checking a compile](../../reference/checking-a-compile.md#expected-output): the warning codes under Expected output
- [Testing the library](../testing-the-library.md): the line showing your `module _ = Make (...)`
- Each guide in `docs/guides/` for a part your board has: update its "Which boards have it" table

Write all of it in clear, English sentences: no obvious AI-slop, no unexplained or non-standard jargon. See [Conventions](../conventions.md#writing-style).

### The board page template

Copy this into `docs/boards/<board>.md` and fill it in.

```markdown
# <Board name>

[Back to the boards](README.md)

Who this is for: a user with a <maker> <board name>.

<A photo of the board, with each part labelled with the field the design reaches it as.>

|              |                                                             |
| ------------ | ----------------------------------------------------------- |
| FPGA         | <family>, `<part number>`: <logic elements>, <block RAM>    |
| Id           | `<board id>`                                                |
| Board module | `Quartzite_<board>.<Board>`, in library `quartzite.<board>` |
| Flash image  | `.pof` or `.jic`, and where it is written                   |

## What a design can use:

### Inputs (`I`)

| Field                 | Width | On the board | Description                                   |
| --------------------- | ----- | ------------ | --------------------------------------------- |
| `clock`               | 1     | <label>      | the primary clock                             |
| `clear`               | 1     | (none)       | the power-on reset                            |
| `other_clocks.<name>` | 1     | <label>      | <frequency>, no reset                         |
| `switches`            | <n>   | <labels>     | the slide switches. Bit 0 is <label>. 1 is up |
| `buttons`             | <n>   | <labels>     | the push buttons. 1 is pressed                |
| `peripherals`         |       |              | see [Peripherals](#peripherals)               |

### Outputs (`O`)

| Field           | Width        | On the board | Description                                                                           |
| --------------- | ------------ | ------------ | ------------------------------------------------------------------------------------- |
| `leds`          | <n>          | <labels>     | 1 is on                                                                               |
| `seven_segment` | <n> displays | <labels>     | whether there is a decimal point. See [Seven-segment displays](../guides/displays.md) |
| `peripherals`   |              |              | see [Peripherals](#peripherals)                                                       |

### Peripherals

| Field     | Direction              | On the board | What it is | Guide               |
| --------- | ---------------------- | ------------ | ---------- | ------------------- |
| `<field>` | in, out, or in and out | <label>      | <one line> | <link to its guide> |

## Clocks

| Input                 | Frequency | In the design                          |
| --------------------- | --------- | -------------------------------------- |
| <label> (pin `<pin>`) | <MHz>     | `i.clock`, with `i.clear` as its reset |

## Not supported yet

<Every part of the board a design cannot reach.>

## Other notes

<Header voltages, 5 V tolerance, jumpers that change an I/O voltage, lines that are input
only.>

## Examples

| Example          | What it does                                  |
| ---------------- | --------------------------------------------- |
| `<example_name>` | <one line, from the example's header comment> |
```
