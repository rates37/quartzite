# BACKEND=intel builds the design with Intel's SDRAM controller, into build-intel.
ifeq ($(BACKEND),intel)
PROJECT := sdram_test_intel
TARGET  := examples/de10_lite/sdram_test/main_intel.exe
BUILD   ?= $(CURDIR)/build-intel
else
PROJECT := sdram_test
TARGET  := examples/de10_lite/sdram_test/main.exe
endif

include ../../example.mk
