PROJECT := vga_console
TARGET  := examples/common/vga_console/main.exe

# Builds for the board in BOARD, into build/$(BOARD).
ANY_BOARD := true

include ../../example.mk

.PHONY: terminal

# Opens nios2-terminal on the running design. What you type appears on the monitor. Ctrl-C
# or Ctrl-D quits.
terminal:
	$(CLI) terminal $(CLI_FLAGS)
