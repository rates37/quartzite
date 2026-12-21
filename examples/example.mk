# Shared rules for the example Makefiles. An example's Makefile sets PROJECT and TARGET and
# includes this file. FLASH_TARGET names where 'make flash' writes on that board, (not
# actually used, just for the make help output).
#
# An example in common/ sets ANY_BOARD and builds for the board in BOARD, with an id as
# 'quartzite boards' prints it, into build/$(BOARD). BOARD reaches dune as an environment
# variable, and the example's dune file writes target.ml from it:
#
#     make compile BOARD=de2_115
#
# Each rule wraps the executable's own flags. quartzite finds the Quartus install at run
# time. Name one that is elsewhere with:
#
#     make program QUARTUS_ROOT=/path/to/intelFPGA_lite/18.1
#
# Only 'make verilog' works with no Quartus. The others need a version for the .qpf, so
# on a machine with no install, give one:
#
#     make project QUARTUS_VERSION=18.1.0
#
# The Quartus executable must be able to read BUILD. With a Windows Quartus under WSL, that
# means it must be on a path below /mnt/.

ROOT    := $(CURDIR)/../../..
BOARD   ?= de10_lite
ifdef ANY_BOARD
BUILD   ?= $(CURDIR)/build/$(BOARD)
else
BUILD   ?= $(CURDIR)/build
endif
DUNE    ?= dune

FLASH_TARGET ?= configuration flash

QUARTUS_ROOT ?=
QUARTUS_VERSION ?=

FLAGS := $(if $(QUARTUS_ROOT),-quartus-root $(QUARTUS_ROOT)) \
         $(if $(QUARTUS_VERSION),-quartus-version $(QUARTUS_VERSION))

RUN := cd $(ROOT) && BOARD=$(BOARD) $(DUNE) exec $(TARGET) --

# The quartzite command line, for what the executable's flags do not cover.
CLI := cd $(ROOT) && $(DUNE) exec bin/main.exe --
CLI_FLAGS := $(if $(QUARTUS_ROOT),-quartus-root $(QUARTUS_ROOT))
SEEDS ?= 1,2,3,4

# Extra flags for 'make clean', e.g., -force to delete a generated file edited since.
CLEAN_FLAGS ?=

.PHONY: help verilog project check estimate compile fit sta assemble sweep program flash hil archive clean

help:
	@echo 'make verilog: print the generated Verilog on stdout (the only target that'
	@echo '              needs no Quartus install)'
	@echo 'make project: write Verilog + .qsf/.sdc/.qpf into $(BUILD)'
	@echo 'make check:   the above, then analysis and synthesis only, in seconds'
	@echo 'make estimate:the above, then estimate Fmax off an early placement, with'
	@echo '              no full fit and no bitstream'
	@echo 'make compile: the above, then compile, running only the Quartus stages'
	@echo '              whose inputs changed'
	@echo 'make fit:     re-emit, then run the fitter alone over the netlist the last'
	@echo '              make check or make compile left'
	@echo 'make sta:     re-emit, then re-analyse timing against the fit the last make'
	@echo '              compile left. Seconds, so trying a constraint costs nothing'
	@echo 'make assemble:re-emit, then write the bitstream from that same fit'
	@echo 'make sweep:   the above, then compile once per seed in SEEDS, ranked by Fmax'
	@echo 'make program: the above, then configure the board over JTAG'
	@echo 'make flash:   the above, but into $(FLASH_TARGET), so the board still'
	@echo '              runs the design after a power cycle'
	@echo 'make hil:     compile and program a hardware-in-the-loop build into'
	@echo '              $(BUILD)-hil. A host drives the switches and keys over JTAG,'
	@echo '              and the physical ones do nothing'
	@echo 'make archive: write $(BUILD)/$(PROJECT).qar, the project in one file'
	@echo 'make clean:   remove everything quartzite and Quartus wrote into $(BUILD),'
	@echo '              leaving a file you edited there by hand'
	@echo
	@echo 'Variables: BOARD=ID           board to build an example in common/ for, as'
	@echo '                              quartzite boards names it (default $(BOARD))'
	@echo '           QUARTUS_ROOT=DIR   Quartus install to use, if it is somewhere'
	@echo '                              quartzite does not look by default'
	@echo '           QUARTUS_VERSION=V  version to put in the .qpf, if no install'
	@echo '           BUILD=DIR          output directory (default $(BUILD))'
	@echo '           SEEDS=LIST         seeds for make sweep (default $(SEEDS))'
	@echo '           CLEAN_FLAGS=-force make clean deletes an edited file too'

verilog:
	$(RUN)

project:
	$(RUN) -project $(PROJECT) -emit-project $(BUILD) $(FLAGS)

check: project
	$(CLI) check -dir $(BUILD) -project $(PROJECT) $(CLI_FLAGS)

sweep: project
	$(CLI) sweep -dir $(BUILD) -project $(PROJECT) -seeds $(SEEDS) $(CLI_FLAGS)

estimate:
	$(RUN) -project $(PROJECT) -emit-project $(BUILD) -estimate $(FLAGS)

compile:
	$(RUN) -project $(PROJECT) -emit-project $(BUILD) -compile $(FLAGS)

# fit, sta and assemble run one stage over what the last compile left in $(BUILD). Each
# re-emits the project first, so the stage reads the current design and .sdc.

fit:
	$(RUN) -project $(PROJECT) -emit-project $(BUILD) -fit $(FLAGS)

sta:
	$(RUN) -project $(PROJECT) -emit-project $(BUILD) -sta $(FLAGS)

assemble:
	$(RUN) -project $(PROJECT) -emit-project $(BUILD) -assemble $(FLAGS)

program:
	$(RUN) -project $(PROJECT) -emit-project $(BUILD) -program $(FLAGS)

flash:
	$(RUN) -project $(PROJECT) -emit-project $(BUILD) -flash $(FLAGS)

# A different bitstream from the production one, so it is built in its own directory.
hil:
	$(RUN) -project $(PROJECT) -emit-project $(BUILD)-hil -hil -program $(FLAGS)

archive: project
	$(CLI) archive -dir $(BUILD) -project $(PROJECT) $(CLI_FLAGS)

# Through the command line, so a file edited by hand in $(BUILD) is reported and kept.
# Does nothing if the project was never emitted.
clean:
	@if [ -d $(BUILD) ]; then $(CLI) clean -dir $(BUILD) -all $(CLEAN_FLAGS); fi
