PROJECT := jtag_registers
TARGET  := examples/de10_lite/jtag_registers/main.exe

include ../../example.mk

.PHONY: host

# Talks to the design over JTAG once 'make program' has loaded it.
host:
	cd $(ROOT) && $(DUNE) exec examples/de10_lite/jtag_registers/host.exe -- $(CLI_FLAGS)
