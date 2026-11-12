# Supported boards

The table below lists all currently supported boards.

| Board             | FPGA                         | Id          | Page (contains more info, board-specific quirks, etc.) |
| ----------------- | ---------------------------- | ----------- | ------------------------------------------------------ |
| Terasic DE10-Lite | MAX 10 `10M50DAF484C7G`      | `de10_lite` | [DE10-Lite](de10-lite.md)                              |
| Terasic DE2-115   | Cyclone IV E `EP4CE115F29C7` | `de2_115`   | [DE2-115](de2-115.md)                                  |

The id is what the `-board` command-line option takes, e.g., `quartzite init hello -board de10_lite`. `quartzite boards` prints the same list as above, with each board's counts, clocks, and peripherals.

Each page lists the fields a design reads and drives on that board, with the label printed next to each part on the board, its clocks, its peripherals, what isn't supported yet, and links to the example projects that use it.

A board not listed here can be added. See [Adding a device or a board](../contributing/porting/README.md). Your contributions are warmly welcome! Note only contributions that have been tested with a real board/chip will be merged.
