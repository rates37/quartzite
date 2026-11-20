PROJECT := probe_counter
TARGET  := examples/common/probe_counter/main.exe

# Builds for the board in BOARD, into build/$(BOARD).
ANY_BOARD := true

include ../../example.mk

.PHONY: host

# Reads the probes and writes the rate source once 'make program' has loaded the design.
host:
	cd $(ROOT) && $(DUNE) exec examples/common/probe_counter/host.exe -- -dir $(BUILD) $(CLI_FLAGS)
