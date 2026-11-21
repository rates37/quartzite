PROJECT := jtag_console
TARGET  := examples/common/jtag_console/main.exe

# Builds for the board in BOARD, into build/$(BOARD).
ANY_BOARD := true

include ../../example.mk

.PHONY: terminal

# Opens nios2-terminal on the running design. Ctrl-C or Ctrl-D quits.
terminal:
	$(CLI) terminal $(CLI_FLAGS)
