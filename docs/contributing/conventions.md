# Conventions

Read two or three neighbouring / similar files before writing a new one. The style aims to be consistent and deliberate. If you're using an AI agent, tell it to match the existing style of the repo, unless there is a valid reason not to.

## Code

### Opens

Modules `open! Base` or `open! Core`: `Core` where `Time_ns`, `Filename` or `Core_unix` are needed (`clock.ml`, `toolchain.ml`, `report.ml`, `board_sim.ml`), `Base` otherwise. `open Hardcaml` where signals are involved. Board and device files may also `open Quartzite`.

### Formatting

ocamlformat 0.29.0 as, pinned in `.ocamlformat`. Don't rely on hand-formatting. Just run `dune build @fmt --auto-promote`.

### No magic numbers

A frequency should be in a `Clock.t`. A block RAM's size comes from `Block_ram.bits`. The reset length is a named value that `Board_sim` reads instead of repeating. Try not to be sloppy, this library is designed with extensibility in mind.

### Dependencies

Do not add an opam package without saying so in the pull request. A new one goes in `dune-project`'s `(depends ...)` and in the `dune` file that uses it. `quartzite.opam` is generated from `dune-project`.

### Public modules

Every module in `src/core` is public as `Quartzite.<Module>` unless `src/core/dune` lists it in `(private_modules ...)`. Adding a file to `src/core` adds it to the API. A private module cannot be reached from `test/`, so it has no tests of its own.

## Naming rules

- Boards are named for the board (e.g., `De10_lite` for the DE10-lite), device modules for the part (e.g., `Device_10m50`), built by a functor over the family, and drivers are named for their function (`Vga`, `Adxl345`)
- A module holding one thing is singular, e.g., `Pin`, not `Pins`. Each board has its own nested `Pins`. A plural core module would shadow it
- Physical names (`key`, `ledr`, `hex0`, `sw`) appear only in a board's pin table and in `Rtl_generator.Top`, and the user shouldn't have to use them much (if at all). A user-facing name is logical (e.g., `buttons`, `leds`, `seven_segment`). Never let `key` reach a user-facing API.

## Errors

- `Or_error.t` for anything the user or the environment can cause. E.g., no Quartus install, a failed compile, a report that does not parse correctly, a PLL frequency that cannot be reached, etc.
- `raise_s [%message ...]` for programmer error and for wrong static data, e.g., a board declaring a bad value, a design returning the wrong number of displays, an index past the end of a board's switches.
- Every error names the thing and says what to do in a hint:

  ```ocaml
  raise_s
    [%message
      "A design must return one glyph per display"
        ~returned:(List.length seven_segment : int)
        ~expected:(B.num_seven_segment : int)
        ~hint:"start from [empty_output], or pad with [Seven_segment.none]"]
  ```

- A board invariant is checked in `Board.Make`, as a named check. See [Architecture](architecture.md#boards).

## `.mli` files

Every public module has an `.mli`, and the `.mli` is documented appropriately. A `(** ... *)` goes on every exposed value, saying what it does and what it is used for. Use `{v ... v}` for literal blocks and `{[ ... ]}` for OCaml examples. `dune build @doc` is the only check of that markup, make sure to run it locally to check after adding or modifying documentation.

Four kinds of file don't have an `.mli`:

- a module made only of functor applications, such as `src/core/design.ml`, where a signature would seal the results
- a `*_intf.ml`, which is signatures already (`board_intf.ml`, `device_intf.ml`, `pll_intf.ml`, `attribute_intf.ml`, `adc_intf.ml`, `ufm_intf.ml`)
- a module under `src/devices/*/`: either one application of a core functor (`device_10m50.ml`, `pll.ml`, `attribute.ml`) or an implementation of an `_intf` signature that carries the documentation (`device.ml`, `adc.ml`, `ufm.ml`)
- a program: `bin/main.ml`, `bin/boards/target_ml.ml`, everything under `examples/`, and `test/`

Never seal a board or a peripheral with a signature. See [Architecture](architecture.md#boards).

## Writing style

This applies to comments, docstrings, everything in `docs/`, the README, commit
messages, and anywhere else text is written. The aim is detailed prose that a careful engineer would write: concise, detailed and specific. In general, it shouldn't read like "AI slop", even if you used AI to help you write it. Unchecked AI writing is mostly bloated, verbose, imprecise, and many other neutral-to-negative adjectives.

### Punctuation:

- No em dashes. AI has made these come across like a red flag (even when used correctly). Instead, use a comma, a colon, parentheses or just split into two or more sentences.
- No trailing ellipses.
- Few semicolons. Two clauses joined by one are almost always clearer as two separate sentences.

### Avoid these constructs / properties

- hype or glorifying descriptions: e.g., powerful, seamless, robust, elegant, comprehensive, leverage. These are subjective and distract the reader. Documentation here should be objective and factual
- empty intensifiers: e.g., simply, just, easily, quickly, of course, obviously. These add nothing of value and just pad the page.
- hedges: e.g., essentially, basically, arguably, fundamentally. These weaken the statement and suggest uncertainty. If something is uncertain, this is fine, but don't hedge or simplify unnecessarily.
- The "not just X, but Y" and "It's not X. It's Y." sentence structures. Just state what it is. I trust the reader to understand what it is not implicitly because I have told them what it is.
- Avoid lists of three written for rhythm
- closing summaries that restate the paragraph. If the reader wants a summary, they can think about what the paragraph has said, or use AI to make one.
- Never use emojis, avoid unnecessary unicode characters. The visualisation of the board is an exception.
- Don't overuse bolding or italics. These tend to be visual distractions.

### No personification:

Nothing here is alive. Code, tools and data do not want, know, see, care, think, try, decide or believe. Be objective. There are some examples below:

| Avoid                          | Write                                                  |
| ------------------------------ | ------------------------------------------------------ |
| the ADC wants a 10 MHz clock   | the ADC requires a 10 MHz clock                        |
| Quartus is picky about quoting | Quartus ignores an attribute whose value is not quoted |
| the design knows its own width | the width comes from the board                         |
| before a design sees them      | before the design reads/accesses them                  |
| what a read sees               | what a read returns                                    |
| the fitter is happy with       | the fitter accepts                                     |

However, a tool doing its intended job is not personification. For example, "the fitter rejects the design" is accurate and acceptable.

### Sentence shape:

- Lead with the subject that performs the action. Avoid a sentence like "What gets simulated is `Rtl_generator.Top`" and prefer structure like "`Rtl_generator.Top` is simulated".
- A `val`'s docstring starts with the verb: E.g., avoid "This parses", and write "Parses jtagconfig output"
- Avoid "X rather than Y" as a habit. State X, and add Y only when a reader would assume it, which is rarely the case.
- Prefer short sentences. Split chained clauses. A sentence should not be the length of a paragraph.
- Use present tense, active voice.

### Be concrete

Give the number, the file, the error code and the exact command. "Error (169026), because Quartus gives an unassigned pin 2.5 V" is much clearer than a message like "a pin configuration problem". The aim is to provide enough detail for the reader to understand the issue. They should not have to guess or look at the source code to understand why an error occurred.

### Comments explain why

A comment says what a reader would otherwise get wrong:

```ocaml
(* A key reads low when pressed on a board wired that way, so "released" is not
   necessarily zero and the inputs cannot be left at their initial value. *)
```

Do not restate the code. Mark something unfinished or unverified with a `TODO:` that says
what is unknown.

Do not write confident comments about code that has never run.

## Docs stay in step with the code

The docs are part of any change. A reader who follows a page and gets a different result has found a bug. Update every page that describes what you changed, in the same pull request.

| You changed                                       | Update                                                                                                        |
| ------------------------------------------------- | ------------------------------------------------------------------------------------------------------------- |
| a public function, type or flag                   | its `.mli`, and every page in `docs/` that names it                                                           |
| what a command prints                             | every page that shows it. Rerun the command and paste the new output. Expect tests may need updating as well. |
| `templates/`                                      | `docs/user/first-design.md`, which quotes them.                                                               |
| a `quartzite` subcommand or flag                  | `docs/reference/command-line.md`.                                                                             |
| a board's pins, fields, clocks or peripherals     | that board's page in `docs/boards/`                                                                           |
| a new board                                       | a page in `docs/boards/` and a row in `docs/boards/README.md`                                                 |
| a driver                                          | its guide in `docs/guides/`                                                                                   |
| a new driver                                      | a guide, a line in `docs/README.md`, and a link from each board page with the part                            |
| an example                                        | `examples/README.md` and the board pages' example tables                                                      |
| what works or what is verified                    | `docs/status.md`                                                                                              |
| supported versions or required Quartus components | `docs/reference/compatibility.md`                                                                             |
| a file path or a heading                          | every link to it. Search the code base for references and update them accordingly.                            |

Each guide in `docs/guides/` for a part of the board has mostly the same sections:

- What it is
- Which boards have it
- The smallest design
- Simulating it
- Compiling it
- Advanced/Misc.

Before making a pull request, or marking a draft PR ready for review:

- Check every name, flag, default and number on the page against the source
- Show only output you ran. If you could not run it, say so in the PR description, and it will remain open until someone has run/verified it
- No broken relative links or anchors in `README.md`, `examples/README.md` and `docs/`
- No page assumes a fixed set of boards. Say "a supported board" and link to the board list.

## Commit messages

An imperative subject line under about 70 characters, no full stop, and no type prefix such
as `feat:`. Add a body for complex changes or when the reason is not visible in the diff:

```
Check board pin counts and port names in Board.Make

A board with no LEDs previously failed with a ppx width error naming
nothing useful. The counts and the four port-name fields are now checked
where the rest of the board invariants are.
```

In general if adding a commit description (past the first line), it should explain what the previous behaviour was, and how the commit changes it, along with why it was necessary/useful.

## Checklist before a pull request:

- [ ] `dune build`, `dune runtest` and `dune build @fmt` clean
- [ ] `dune build @doc` clean, if you touched a docstring
- [ ] every new public module has an `.mli` with docstrings
- [ ] new behaviour has a test, and a new check has a test that makes it fail
- [ ] the docs that describe the change are updated, and their checks pass
- [ ] prose follows the writing style: no em dashes, no personification, no hype
- [ ] anything needing Quartus or a board was run, and the output is in the pull request
- [ ] a new dependency is called out and justified clearly
