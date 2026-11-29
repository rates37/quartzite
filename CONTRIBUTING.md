# Contributing

Boards, drivers, fixes and bug reports are all warmly welcome. Start at [docs/contributing/README.md](docs/contributing/README.md): what is in scope, the build loop, the architecture, the conventions, and how to port a board or write a driver.

Before a pull request, run `dune build`, `dune runtest` and `dune build @fmt`, and for a change that touches Quartus or a board, run it on one and paste the output into the pull request. I might not have the board/target platform you're adding support for, so it's your responsibility to include enough info to convince me your changes are valid. You might get asked to provide more evidence / tests on your PR before it is merged, depending on the size of the change.

To report a bug, open an issue clearly stating your board, Quartus version, operating system, the command you ran and its full output, and the output of `quartzite version` and `quartzite doctor`.
