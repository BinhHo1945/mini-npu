# Purpose: Run the complete Mini NPU verification and qualification flow.
# Ports/Parameters: CFG=arr8/arr16, TEST=T01..T15, SEED and SEEDS select runs.
#                 MINI_NPU_RUN_TAG names the sim_out directory for a run.
#                 MINI_NPU_RESUME=1 retains validated passing tuples from that run.
# Operation: Python owns simulator working directories, result checks and reports.

PYTHON ?= python3
VLIB ?= vlib
VLOG ?= vlog
VSIM ?= vsim
VERILATOR ?= verilator
CFG ?= arr8
TEST ?= T01
SEED ?= 1
SEEDS ?= 10
WAVE ?= 0
VERBOSE ?= 0

RUNNER = "$(PYTHON)" regression.py --vlib "$(VLIB)" --vlog "$(VLOG)" --vsim "$(VSIM)" --verilator "$(VERILATOR)"

.PHONY: compile run regress golden cov report selfcheck lint traceability ci clean

# Compile the actual RTL file list and DV in an isolated simulation library.
compile:
	$(RUNNER) compile

run:
	$(RUNNER) run --cfg "$(CFG)" --test "$(TEST)" --seed "$(SEED)" $(if $(filter 1,$(WAVE)),--wave) $(if $(filter 1,$(VERBOSE)),--verbose)

regress:
	$(RUNNER) regress --seeds "$(SEEDS)"

# Model qualification and checker inputs are independently replayable.
golden:
	"$(PYTHON)" -m pytest -q test_golden.py

selfcheck:
	$(RUNNER) selfcheck

lint:
	$(RUNNER) lint

traceability:
	$(RUNNER) traceability

# Coverage merge and summary generation share the same input manifest.
cov:
	$(RUNNER) cov

report:
	$(RUNNER) report

ci:
	$(RUNNER) ci --seeds "$(SEEDS)"

clean:
	$(RUNNER) clean
