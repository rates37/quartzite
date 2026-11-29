## What this changes

<!-- What the change does, why it is important, and how the change works (if non-trivial). Also link the issue it fixes if there is an existing issue. -->

## Output from a board

<!-- For a change that touches Quartus or a board: the board, the command you ran, and its output.
     The maintainer may not have the board, so this is the main evidence you can provide to show
     that the change works. Delete this section if the change needs neither Quartus nor a board. -->

## Checklist

- [ ] `dune build`, `dune runtest` and `dune build @fmt` clean
- [ ] `dune build @doc` clean, if you touched a docstring
- [ ] every new public module has an `.mli` with docstrings
- [ ] new behaviour has a test, and a new check has a test that makes it fail
- [ ] the docs that describe the change are updated, and their checks pass
- [ ] anything needing Quartus or a board was run, and the output is in the pull request
- [ ] a new dependency is called out and justified
