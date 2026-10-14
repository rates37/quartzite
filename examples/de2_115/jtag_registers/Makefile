PROJECT := jtag_registers
TARGET  := examples/de2_115/jtag_registers/main.exe

# The DE2-115 loads its configuration from a serial flash beside the FPGA
FLASH_TARGET := the EPCS configuration device

include ../../example.mk

.PHONY: host

# Talks to the design over JTAG once 'make program' has loaded it.
host:
	cd $(ROOT) && $(DUNE) exec examples/de2_115/jtag_registers/host.exe -- $(CLI_FLAGS)
