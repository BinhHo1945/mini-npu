# =============================================================================
# Purpose : static checks of the RTL.
# Targets : lint   - Verilator --lint-only -Wall for both configurations.
#           questa - compile rtl/rtl.f with Questa into sim_out/.
#           all    - both.
# Operation: run as "make -C rtl <target>"; recipes run at the repository root.
# =============================================================================
ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST)))..)

VERILATOR ?= verilator
VLIB      ?= vlib
VLOG      ?= vlog

FILELIST := rtl/rtl.f
TOP      := npu_top
QLIB     := sim_out/rtl_questa/work

# The tools need a writable temporary directory.
export TMP  := $(ROOT)/sim_out/rtl_questa
export TEMP := $(TMP)

.PHONY: all lint questa

all: lint questa

lint:
	cd "$(ROOT)" && $(VERILATOR) --lint-only -Wall -f $(FILELIST) --top-module $(TOP) -GARR=8 -GPAR=8
	cd "$(ROOT)" && $(VERILATOR) --lint-only -Wall -f $(FILELIST) --top-module $(TOP) -GARR=16 -GPAR=16

questa:
	cd "$(ROOT)" && rm -rf $(QLIB) && mkdir -p $(dir $(QLIB)) && $(VLIB) $(QLIB)
	cd "$(ROOT)" && $(VLOG) -sv -work $(QLIB) -f $(FILELIST)
