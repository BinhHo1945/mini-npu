# Changelog

## [0.1.4] - 2026-12-30

### Added

- RTL of `npu_top` for `ARR`/`PAR` of 8 and 16: AXI4-Lite registers, DMA and compute queues with FENCE, AXI4 DMA engine, systolic array core and vector unit.
- `rtl/rtl.f` and `rtl/Makefile` with Verilator lint and Questa compile targets.
- README section on the RTL layout and checks.

## [0.1.2] - 2026-12-30

### Added

- Sampled control model for FIFO issue, compute and FENCE retirement, simultaneous completions, bus errors and recovery.

## [0.1.1] - 2026-12-30

### Added

- Integer golden model for command admission, DMA and all compute operations.
- Pytest checks for worked examples, arithmetic, layouts and transfer geometry.

## [0.1.0] - 2026-12-30

### Added

- Repository ignore rules for local instructions, simulator artifacts and generated results.
- Verification plan and requirement traceability for the frozen Mini NPU specification.
