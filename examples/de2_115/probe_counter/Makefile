PROJECT := probe_counter
TARGET  := examples/de2_115/probe_counter/main.exe

# The DE2-115 loads its configuration from a serial flash beside the FPGA
FLASH_TARGET := the EPCS configuration device

include ../../example.mk

.PHONY: host

# Reads the probes and writes the rate source once 'make program' has loaded the design.
host:
	cd $(ROOT) && $(DUNE) exec examples/de2_115/probe_counter/host.exe -- -dir $(BUILD) $(CLI_FLAGS)
