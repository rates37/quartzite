# Driver for the blinker example
#
# Everything here is a thin wrapper over the executable's own flags. No Quartus path or
# version is written down below; quartzite finds the install at runtime.
#
# If your Quartus isn't in one of the places it looks, explicitly state it:
#
#     make program QUARTUS_ROOT=/path/to/intelFPGA_lite/18.1
#
# Only 'make verilog' works with no Quartus at all. The other targets need a version for
# the .qpf, so on a machine without an install, supply one:
#
#     make project QUARTUS_VERSION=18.1.0
#
# BUILD has to be somewhere the Quartus executable can read. Under WSL with a Windows
# Quartus that means a path below /mnt/

ROOT    := $(CURDIR)/../../..
TARGET  := examples/de10_lite/blinker/main.exe
BUILD   ?= $(CURDIR)/build
DUNE    ?= dune
PROJECT := blinker

QUARTUS_ROOT ?=
QUARTUS_VERSION ?=

FLAGS := $(if $(QUARTUS_ROOT),-quartus-root $(QUARTUS_ROOT)) \
         $(if $(QUARTUS_VERSION),-quartus-version $(QUARTUS_VERSION))

RUN := cd $(ROOT) && $(DUNE) exec $(TARGET) --

.PHONY: help verilog project compile program flash clean

help:
	@echo 'make verilog: print the generated Verilog on stdout (the only target that'
	@echo '              needs no Quartus install)'
	@echo 'make project: write Verilog + .qsf/.sdc/.qpf into $(BUILD)'
	@echo 'make compile: the above, then run a full Quartus compile'
	@echo 'make program: the above, then configure the board over JTAG'
	@echo 'make flash:   the above, but into configuration flash, so the board still'
	@echo '              runs the design after a power cycle'
	@echo 'make clean:   remove $(BUILD)'
	@echo
	@echo 'Variables: QUARTUS_ROOT=DIR   Quartus install to use, if it is somewhere'
	@echo '                              quartzite does not look by default'
	@echo '           QUARTUS_VERSION=V  version to put in the .qpf, if no install'
	@echo '           BUILD=DIR          output directory (default $(BUILD))'

verilog:
	$(RUN)

project:
	$(RUN) -project $(PROJECT) -emit-project $(BUILD) $(FLAGS)

compile:
	$(RUN) -project $(PROJECT) -emit-project $(BUILD) -compile $(FLAGS)

program:
	$(RUN) -project $(PROJECT) -emit-project $(BUILD) -program $(FLAGS)

flash:
	$(RUN) -project $(PROJECT) -emit-project $(BUILD) -flash $(FLAGS)

clean:
	rm -rf $(BUILD)
