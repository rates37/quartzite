PROJECT := vga_console
TARGET  := examples/de10_lite/vga_console/main.exe

include ../../example.mk

.PHONY: terminal

# Opens nios2-terminal on the running design. What you type appears on the monitor. Ctrl-C
# or Ctrl-D quits.
terminal:
	$(CLI) terminal $(CLI_FLAGS)
