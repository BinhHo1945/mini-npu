# Changelog

## [0.1.12] - 2026-12-31

### Fixed

- Update the coverage bin count in the README for the specification 1.1 sign-off.

## [0.1.11] - 2026-12-31

### Added

- Cover ERR-014 admission, invalid commands, full target queues and rejection priority on failing AXI read and write handshakes.
- Generate per-scenario ERR-014 sign-off evidence from both configurations.

### Fixed

- Preserve the pre-edge PUSH rejection and REJECT update on a coincident DMA failure in the golden control model and black-box checker.
- Include the frozen specification in regression checkpoint identity.

## [0.1.10] - 2026-12-30

### Changed

- Update the verification plan for the SPEC 1.1 coincident PUSH rejection and DMA failure rules.

## [0.1.9] - 2026-12-30

### Changed

- Specification 1.1: a `PUSH` rejected by section 9.1 on a bus error edge responds `SLVERR` and updates `REJECT` (ERR-014).

## [0.1.8] - 2026-12-30

### Changed

- Report the open same-edge PUSH precedence cases and the supplemental FSM coverage results.

### Fixed

- Generate RTL revision and rejection and reset evidence from CI inputs and passing runs.
- Preserve checkpoint validity across documentation-only commits.

## [0.1.7] - 2026-12-30

### Added

- Frozen Mini NPU specification.

### Changed

- Rewrite the README with the architecture, verification results and commands.
- Remove file paths and external links from the documentation.

## [0.1.6] - 2026-12-30

### Changed

- Publish the passing 246-run sign-off for both array configurations.

### Fixed

- Normalize space-padded Questa assertion IDs when recording or resuming a run.

## [0.1.5] - 2026-12-30

### Added

- Resume support for passing CI tuples with unchanged RTL revision and DV inputs.

### Changed

- Collect DUT-only code coverage from representative tests while retaining the full functional seed matrix.

### Fixed

- Resolve the Questa work library through a run-local INI file.
- Check only the completed write burst against stored data when reset interrupts the B response, and check the untouched suffix.
- Record individual reserved-opcode and invalid-field coverage after their rejection checks pass.
- Keep sign-off pending while any planned replay or checker qualification lacks a passing result.

## [0.1.4] - 2026-12-30

### Added

- RTL of `npu_top` for `ARR`/`PAR` of 8 and 16: AXI4-Lite registers, DMA and compute queues with FENCE, AXI4 DMA engine, systolic array core and vector unit.
- RTL source list and Makefile with Verilator lint and Questa compile targets.
- README section on the RTL layout and checks.

## [0.1.3] - 2026-12-30

### Added

- Top-level SystemVerilog testbench, AXI memory responder and black-box assertions.
- Seeded vector programs for all planned tests, including the MNIST and transformer demos.
- Regression, fault qualification, coverage merge, traceability and sign-off reporting.

### Changed

- Recorded checker probes, tool availability and port-only limits in the verification plan.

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
