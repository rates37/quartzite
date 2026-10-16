PROJECT := jtag_console
TARGET  := examples/de2_115/jtag_console/main.exe

# The DE2-115 loads its configuration from a serial flash beside the FPGA
FLASH_TARGET := the EPCS configuration device

include ../../example.mk

.PHONY: terminal

# Opens nios2-terminal on the running design. Ctrl-C or Ctrl-D quits.
terminal:
	$(CLI) terminal $(CLI_FLAGS)
