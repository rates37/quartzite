# Shared driver for the example Makefiles.
#
# An example's Makefile sets PROJECT and TARGET and includes this file. FLASH_TARGET is
# where 'make flash' writes on that board, and is only used in the help text.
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
BUILD   ?= $(CURDIR)/build
DUNE    ?= dune

FLASH_TARGET ?= configuration flash

QUARTUS_ROOT ?=
QUARTUS_VERSION ?=

FLAGS := $(if $(QUARTUS_ROOT),-quartus-root $(QUARTUS_ROOT)) \
         $(if $(QUARTUS_VERSION),-quartus-version $(QUARTUS_VERSION))

RUN := cd $(ROOT) && $(DUNE) exec $(TARGET) --

# The quartzite command line, for what the executable's flags do not cover.
CLI := cd $(ROOT) && $(DUNE) exec bin/main.exe --
CLI_FLAGS := $(if $(QUARTUS_ROOT),-quartus-root $(QUARTUS_ROOT))
SEEDS ?= 1,2,3,4

# Extra flags for 'make clean', which is where -force goes: it deletes a generated file
# that has been edited since, and is the only way to clean a directory emitted by a
# version of quartzite that wrote no manifest.
CLEAN_FLAGS ?=

.PHONY: help verilog project check estimate compile fit sta assemble sweep program flash archive clean

help:
	@echo 'make verilog: print the generated Verilog on stdout (the only target that'
	@echo '              needs no Quartus install)'
	@echo 'make project: write Verilog + .qsf/.sdc/.qpf into $(BUILD)'
	@echo 'make check:   the above, then analysis and synthesis only, in seconds'
	@echo 'make estimate:the above, then estimate Fmax off an early placement, with'
	@echo '              no full fit and no bitstream'
	@echo 'make compile: the above, then run a full Quartus compile'
	@echo 'make fit:     re-emit, then run the fitter alone over the netlist the last'
	@echo '              make check or make compile left'
	@echo 'make sta:     re-emit, then re-analyse timing against the fit the last make'
	@echo '              compile left. Seconds, so trying a constraint costs nothing'
	@echo 'make assemble:re-emit, then write the bitstream from that same fit'
	@echo 'make sweep:   the above, then compile once per seed in SEEDS, ranked by Fmax'
	@echo 'make program: the above, then configure the board over JTAG'
	@echo 'make flash:   the above, but into $(FLASH_TARGET), so the board still'
	@echo '              runs the design after a power cycle'
	@echo 'make archive: write $(BUILD)/$(PROJECT).qar, the project in one file'
	@echo 'make clean:   remove everything quartzite and Quartus wrote into $(BUILD),'
	@echo '              leaving a file you edited there by hand'
	@echo
	@echo 'Variables: QUARTUS_ROOT=DIR   Quartus install to use, if it is somewhere'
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

# These three run one stage over what the last compile left in $(BUILD). Each re-emits the
# project first, so an edited design or .sdc is what the stage reads.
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

archive: project
	$(CLI) archive -dir $(BUILD) -project $(PROJECT) $(CLI_FLAGS)

# Through the CLI rather than 'rm -rf', so a file edited in $(BUILD) by hand is reported
# and left. Pass -force to delete it too. Nothing to do if the project was never emitted.
clean:
	@if [ -d $(BUILD) ]; then $(CLI) clean -dir $(BUILD) -all $(CLEAN_FLAGS); fi
