ROOT    := $(CURDIR)/../../..
BUILD   ?= $(CURDIR)/build
DUNE    ?= dune

FLASH_TARGET ?= configuration flash

QUARTUS_ROOT ?=
QUARTUS_VERSION ?=

FLAGS := $(if $(QUARTUS_ROOT),-quartus-root $(QUARTUS_ROOT)) \
         $(if $(QUARTUS_VERSION),-quartus-version $(QUARTUS_VERSION))

RUN := cd $(ROOT) && $(DUNE) exec $(TARGET) --

CLI := cd $(ROOT) && $(DUNE) exec bin/main.exe --
CLI_FLAGS := $(if $(QUARTUS_ROOT),-quartus-root $(QUARTUS_ROOT))
SEEDS ?= 1,2,3,4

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

clean:
	@if [ -d $(BUILD) ]; then $(CLI) clean -dir $(BUILD) -all $(CLEAN_FLAGS); fi
