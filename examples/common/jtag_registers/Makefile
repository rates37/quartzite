PROJECT := jtag_registers
TARGET  := examples/common/jtag_registers/main.exe

# Builds for the board in BOARD, into build/$(BOARD).
ANY_BOARD := true

include ../../example.mk

.PHONY: host

# Talks to the design over JTAG once 'make program' has loaded it.
host:
	cd $(ROOT) && $(DUNE) exec examples/common/jtag_registers/host.exe -- $(CLI_FLAGS)
