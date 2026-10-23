PROJECT := jtag_console
TARGET  := examples/de10_lite/jtag_console/main.exe

include ../../example.mk

.PHONY: terminal

# Opens nios2-terminal on the running design. Ctrl-C or Ctrl-D quits.
terminal:
	$(CLI) terminal $(CLI_FLAGS)
