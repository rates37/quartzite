PROJECT := probe_counter
TARGET  := examples/de10_lite/probe_counter/main.exe

include ../../example.mk

.PHONY: host

# Reads the probes and writes the rate source once 'make program' has loaded the design.
host:
	cd $(ROOT) && $(DUNE) exec examples/de10_lite/probe_counter/host.exe -- -dir $(BUILD) $(CLI_FLAGS)
