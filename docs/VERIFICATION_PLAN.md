# Mini NPU Verification Plan

The keywords **shall**, **shall not**, **should** and **may** follow RFC 2119.

| Field | Value |
|---|---|
| Baseline | NPU-SPEC, version 1.0, frozen 2026-12-29 |
| DUT | `npu_top` |
| Configurations | `arr8` (ARR=8, PAR=8), `arr16` (ARR=16, PAR=16) |

| Revision | Date | Change |
|---|---|---|
| 1.0 | 2026-12-30 | Initial verification plan. |
| 1.1 | 2026-12-30 | Record tool probes, timing qualification and RTL availability. |

## 1. Introduction

| Subject | Directive |
|---|---|
| Goal | Demonstrate compliance through DUT ports in both configurations. |
| Scope | All normative interface, register, memory, command, arithmetic, timing, error and reset rules. Include Appendices A–C as directed workloads. |
| References | NPU-SPEC and its AMBA AXI/ACE reference govern the DUT. Follow the SystemVerilog testbench template with the project DV exceptions. Structure testpoints and coverage using the OpenTitan Testplanner, UART plan and USBDEV plan. |
| Exclusions | Synthesis, features in §13, formal and direct checks of informative microarchitecture in §7.6. |

## 2. DUT and verification environment

| Component | Directive |
|---|---|
| Testbench | Instantiate one DUT in `tb_top.sv` per elaboration. Use `+TEST`, `+CFG` and `+SEED`. Reset before every independent test. Drive at negedge. |
| Host | Schedule AW, W and AR independently. Hold valid and payload until handshake. Delay BREADY and RREADY and overlap independent reads and writes. |
| AXI responder | Use a byte-addressed sparse image and independent expected image. Supply ideal and seeded-delay modes. Inject read responses by burst/beat and write responses by burst. Hold response payload through handshake. Reset the responder with the DUT. |
| Scoreboard | Sample pre-edge CMD and queue state. Predict FIFO issue, barriers, compute retirement, error and status from port history. Match all bursts, byte lanes and results in order. Compare the entire modeled external image and protect untouched internal records with store-back guards. Check quiescence, rejected command side effects and X/Z. |
| SVA | Use a ports-only checker with derived protocol state, plain `assert property`, explicit instances and per-property antecedent/completion/failure counts. Instantiate a second copy with deliberate input corruption for self-checking. |
| Coverage | Use explicit SystemVerilog counters and Python classifications for arithmetic. Merge observations across checked run tuples. |
| Technology and limits | Plain SystemVerilog, Python/pytest, manual coverage and make. Seed random-lite with `$urandom`. Exchange vectors by file. Do not use UVM, randomized classes, covergroups, DPI, program blocks, DUT hierarchy, sub-block DUTs or RTL mutation. |

### Environment findings

| Item | Status |
|---|---|
| RTL file list | `rtl.f` now feeds Questa compilation and Verilator -Wall lint for both configurations. |
| Questa | Starter FSE 2025.2 compiled and linted the DV SystemVerilog sources with zero warnings. The standalone checker elaborated and accepted the §8.3 pin sequence. An early busy deassertion in a corrupted sequence triggered A12 at E47. |
| Verilator | UCRT64 provides 5.054. RTL lint passed at `ARR/PAR=8` and `ARR/PAR=16`. |
| Python | MSYS2 UCRT64 Python imports pytest and NumPy. The golden/control unit suite and all default seeded vector generation ran on both configurations. |
| License | The installed Questa license permits one simulation session at a time. Execute jobs serially. |
| Code coverage | Questa saves a DUT-only coverage database. Collect one reproducible seed for each testpoint except the concurrency, GEMM stress and soak tests, whose full functional runs remain in the matrix. Exercise instrumented GEMM through the MNIST workload. Use T05 seed 2 to sample DMA geometry separately from the maximum-row workload. Try `vlog +cover` / `vsim -coverage` then Verilator `--coverage`. Use summary results only. Record the reason if neither runs. |
| FSM transition follow-up | Replayed T07, T08 and T13 at seed 1 on both configurations with DUT-only FSM instrumentation. Merge each configuration's supplemental captures with its original 12-run sample using Questa and compare summary totals. Both configurations remained at 63 of 82 transitions. Keep the 19 misses per configuration open. Summary counts and port evidence do not identify individual transitions or establish their reachability. |
| Optional SVA | Avoid reliance on bind, cover, assume or restrict. Use explicit instances and antecedent counters. |

## 3. Traceability matrix

A dash indicates a scoreboard, model or tool check. BUILD is a mandatory compile, lint or DV technology check. Coverage entries identify groups detailed in §6.

| Requirement | Test | SVA | Coverage | Verification area |
|---|---|---|---|---|
| REG-001 | T01 | A01, A02 | G01 | Register access and state |
| REG-002 | T01 | A03, A04 | G01 | Register access and state |
| REG-003 | T01 | A06 | G01 | Register access and state |
| REG-004 | T03, T12 | A11 | G03 | Register access and state |
| REG-005 | T01, T04 | A06 | G01 | Register access and state |
| REG-006 | T02, T06 | A06 | G02 | Register access and state |
| MEM-001 | T08 | — | G08 | Memory record layout and retention |
| MEM-002 | T08 | — | G08 | Memory record layout and retention |
| MEM-003 | T09 | — | G09 | Memory record layout and retention |
| MEM-004 | T09, T11 | — | G09 | Memory record layout and retention |
| MEM-005 | T10 | — | G10 | Memory record layout and retention |
| MEM-006 | T10, T11 | — | G10 | Memory record layout and retention |
| QUE-001 | T03, T13 | A12 | G03 | Queue and barrier |
| QUE-002 | T07 | A12, A14 | G07 | Queue and barrier |
| QUE-003 | T03 | A13 | G03 | Queue and barrier |
| QUE-004 | T03, T07 | A13 | G03 | Queue and barrier |
| QUE-005 | T03, T06, T13 | A12 | G03 | Queue and barrier |
| QUE-006 | T03, T07 | A12 | G03 | Queue and barrier |
| QUE-007 | T07 | A07, A09 | G07 | Queue and barrier |
| QUE-008 | T07 | A12, A14 | G07 | Queue and barrier |
| DMA-001 | T05 | — | G05 | DMA byte and burst protocol |
| DMA-002 | T05 | A09 | G05 | DMA byte and burst protocol |
| DMA-003 | T05 | A08 | G05 | DMA byte and burst protocol |
| DMA-004 | T05 | A08, A09 | G05 | DMA byte and burst protocol |
| DMA-005 | T05 | A10 | G05 | DMA byte and burst protocol |
| DMA-006 | T05 | — | G05 | DMA byte and burst protocol |
| DMA-007 | T05, T06 | A09 | G05 | DMA byte and burst protocol |
| DMA-008 | T05, T06 | A10 | G05 | DMA byte and burst protocol |
| DMA-009 | T05, T06 | A07 | G05 | DMA byte and burst protocol |
| DMA-010 | T05 | A09 | G05 | DMA byte and burst protocol |
| NUM-001 | T08, T09, T10, T11 | — | G08 | Exact integer arithmetic and masks |
| NUM-002 | T08, T09, T10, T11 | — | G08 | Exact integer arithmetic and masks |
| NUM-010 | T08 | — | G08 | Exact integer arithmetic and masks |
| NUM-011 | T08 | — | G08 | Exact integer arithmetic and masks |
| NUM-012 | T08 | — | G08 | Exact integer arithmetic and masks |
| NUM-013 | T08 | — | G08 | Exact integer arithmetic and masks |
| NUM-014 | T08 | — | G08 | Exact integer arithmetic and masks |
| NUM-020 | T09 | — | G09 | Exact integer arithmetic and masks |
| NUM-021 | T09 | — | G09 | Exact integer arithmetic and masks |
| NUM-030 | T10 | — | G10 | Exact integer arithmetic and masks |
| NUM-031 | T10 | — | G10 | Exact integer arithmetic and masks |
| NUM-032 | T10 | — | G10 | Exact integer arithmetic and masks |
| NUM-033 | T10 | — | G10 | Exact integer arithmetic and masks |
| NUM-034 | T10 | — | G10 | Exact integer arithmetic and masks |
| NUM-035 | T10 | — | G10 | Exact integer arithmetic and masks |
| NUM-036 | T10 | — | G10 | Exact integer arithmetic and masks |
| NUM-037 | T10 | — | G10 | Exact integer arithmetic and masks |
| NUM-040 | T11 | — | G11 | Exact integer arithmetic and masks |
| NUM-050 | T11 | — | G11 | Exact integer arithmetic and masks |
| NUM-051 | T11 | — | G11 | Exact integer arithmetic and masks |
| NUM-052 | T11 | — | G11 | Exact integer arithmetic and masks |
| NUM-060 | T11 | — | G11 | Exact integer arithmetic and masks |
| NUM-061 | T11 | — | G11 | Exact integer arithmetic and masks |
| NUM-070 | T09, T10, T11 | — | G09 | Exact integer arithmetic and masks |
| NUM-071 | T09, T10, T11 | — | G09 | Exact integer arithmetic and masks |
| NUM-072 | T08, T09, T10, T11 | A15 | G08 | Exact integer arithmetic and masks |
| TIM-001 | T02 | A01 | G02 | Sampled timing |
| TIM-002 | T02 | A02 | G02 | Sampled timing |
| TIM-003 | T02 | A03 | G02 | Sampled timing |
| TIM-004 | T02 | A04, A06 | G02 | Sampled timing |
| TIM-005 | T02 | A05 | G02 | Sampled timing |
| TIM-010 | T03, T07 | A12 | G04 | Sampled timing |
| TIM-011 | T03, T08, T09, T10, T11 | A12 | G04 | Sampled timing |
| TIM-012 | T03 | A12 | G04 | Sampled timing |
| TIM-013 | T03 | A13 | G04 | Sampled timing |
| TIM-014 | T02, T03, T06 | A06, A12 | G04 | Sampled timing |
| TIM-020 | T05, T07 | A09, A14 | G05 | Sampled timing |
| TIM-021 | T03, T05 | A12, A14 | G04 | Sampled timing |
| TIM-022 | T05 | A14 | G05 | Sampled timing |
| TIM-023 | T07, T13 | A14 | G07 | Sampled timing |
| ERR-001 | T04, T06 | A06, A12 | G06 | Reject, flush and recovery |
| ERR-002 | T04 | A06 | G06 | Reject, flush and recovery |
| ERR-003 | T04, T05 | A06 | G06 | Reject, flush and recovery |
| ERR-004 | T04 | A06 | G06 | Reject, flush and recovery |
| ERR-005 | T04 | A06 | G06 | Reject, flush and recovery |
| ERR-006 | T04, T09 | A06 | G06 | Reject, flush and recovery |
| ERR-007 | T04, T10 | A06 | G06 | Reject, flush and recovery |
| ERR-010 | T06 | A09, A16 | G06 | Reject, flush and recovery |
| ERR-011 | T06 | A06, A16 | G06 | Reject, flush and recovery |
| ERR-012 | T06 | A12, A16 | G06 | Reject, flush and recovery |
| ERR-013 | T06 | A12, A16 | G06 | Reject, flush and recovery |
| ERR-014 | T06 | A06, A16 | G06 | Reject, flush and recovery |
| ERR-015 | T06 | A06, A16 | G06 | Reject, flush and recovery |
| RST-001 | T12 | A17 | G12 | Reset and restart |
| RST-002 | T12 | A06, A17 | G12 | Reset and restart |
| RST-003 | T12 | — | G12 | Reset and restart |
| RST-004 | T12 | A17 | G12 | Reset and restart |
| RST-005 | T12 | A18 | G12 | Reset and restart |
| OBS-001 | T08, T14 | — | G08 | Port observability method |
| OBS-002 | T09, T10, T11, T15 | — | G09 | Port observability method |
| OBS-003 | T10 | — | G10 | Port observability method |
| OBS-004 | T03, T08, T09, T10, T11 | A12 | G04 | Port observability method |
| OBS-005 | T05 | A08, A09, A10 | G05 | Port observability method |
| OBS-006 | T03, T07 | A11, A12, A13 | G03 | Port observability method |
| OBS-007 | T06 | A06, A16 | G06 | Port observability method |
| CON-001 | BUILD | — | G16 | Build and design constraints |
| CON-002 | BUILD | — | G16 | Build and design constraints |
| CON-003 | BUILD | — | G16 | Build and design constraints |
| CON-004 | T12 | — | G12 | Build and design constraints |
| §3 port and parameter tables | BUILD, T01, T05, T12 | A01–A05, A07–A10, A15, A17 | G01, G05, G12, G16 | Port widths, names, directions and parameter values |
| §4 register table | T01, T02, T04, T06, T12 | A01–A06, A17 | G01, G02 | Every register, field, reserved bit and reset value |
| §5 memory table | T05, T08, T09, T10, T11 | A08–A10 | G05, G08–G11 | Record depth, width, index, direction and packing |
| §6.1 encoding tables | T03, T04, T05, T08, T09, T10, T11, T13 | A06, A12, A13 | G03, G06, G13 | All opcodes, field boundaries and unused bits |
| §6.3 worked DMA | T05 | A08–A10 | G05 | 0x1FFD, 16 bytes, address/length 0x1FF8/0 and 0x2000/1, masks E0 FF 1F |
| §8.1–8.4 timing tables | T02, T03, T05, T07, T08, T09, T10, T11 | A01–A06, A11–A14 | G02, G04, G05 | Every latency row and sampled event |
| §9.1 priority table | T04, T06 | A06, A12, A16 | G06 | All reasons and satisfiable predicate combinations |
| §12 acceptance | BUILD, T01–T15 | A01–A18 | G01–G16 | Both configurations and both demos |
| Appendix A.1–A.8 | T08, T09, T10, T11 | A12 | G08–G11 | Literal known answers where applicable, configuration-specific tiling |
| Appendix B | T14 | A08–A14 | G14 | All 15 steps, hidden tensor and scores |
| Appendix C | T15 | A08–A14 | G15 | All 18 operations, intermediate results and stats |

## 4. Test plan

Directed seeds are per configuration. The default for random-lite is ten fixed seeds per test per configuration. Run each test independently with a watchdog.

| Test | Name | Objective | Stimulus | Checks | Requirements | Seeds |
|---|---|---|---|---|---|---|
| T01 | Register map | Exhaust register decode and access effects | Read all 256 byte offsets. Full-strobe writes at all offsets and every partial strobe at RW/WO offsets. CMD walking bits and reserved field patterns. Accepted and rejected PUSH. | Responses, read values, illegal access side effects, CMD retention and idle pins. | REG-001–006 | 1 |
| T02 | AXI4-Lite timing | Exact handshake and snapshots | AW first, W first, simultaneous, independent AR, overlapping read/write of same/different CSR, random response stalls. | Ready equations, next-edge valid, stall stability, old read value and no orphan response. Capture QLEVEL and DONE transitions. | TIM-001–005, TIM-014, REG-006 | 10 |
| T03 | Queues and barriers | Verify admission, FIFO and barriers | Hold DMA with AXI delays and run long compute. Fill each FIFO separately and both. FENCE with all engine busy pairs, asymmetric heads, queued followers, chained barriers and concurrent retirements. | Depth and admission sampled before edge. Verify issue, FENCE and retire cycles, count and FIFO result signatures. | QUE-001–006, TIM-010–014, TIM-021, REG-004, OBS-004, OBS-006 | 10 |
| T04 | Rejections | Exhaust invalid commands and priority | Opcodes 9–15, eight memory codes both directions, zero rows/records, record endpoint and overflow, external end at and past 2^32, stride overflow, all dimension bounds, LINEAR span and ATTN alias errors. Combine invalid, queue full and err. Vary unused bits. | Compare reason priority, response, unaffected architecture and external image, and subsequent accepted work. | ERR-001–007, REG-003, REG-005 | 10 |
| T05 | DMA | Verify byte and burst geometry | All eight memory codes in legal directions, first/last records, start/end lanes 0–7, 1–16 beats, split bursts and 4 KB crossings including §6.3. External/internal strides zero, overlapping, contiguous and gapped. Ideal and delayed AXI. | Exact transcript, strobe masks, ignored LOAD padding, ascending later-row-wins, whole memory comparison and ideal-response bound. Observe LOAD-only data through compute. | MEM-001–005, DMA-001–010, TIM-020–022, ERR-003, OBS-005 | 10 |
| T06 | Errors and recovery | Drain burst and flush commands | Both failing responses, each first/interior/last burst, each first/interior/last read beat, mixed failing responses, OKAY/EXOKAY. Include normal/same-edge compute issue, queued work, legal PUSH at failure edge, CTRL and valid recovery. | Drain respected, first code and burst address, e+1 error and flush, correct DONE and compute, no extra burst. Disregard undefined destination bytes. | ERR-001, ERR-010–015, OBS-007 | 10 |
| T07 | Concurrency | Verify independent execution | Each compute opcode with LOAD and STORE on disjoint or read-only shared records. Vary which engine issues first. Use barriers for dependent work. | Compare with isolated execution. Measure compute cycle count exactly and DMA progress under fair delays. | QUE-002, QUE-004, QUE-006–008, TIM-010–014, TIM-020–023 | 10 |
| T08 | GEMM | Check integer datapath and layouts | A.1, M=1/15/16/17/63/64, K/N tile neighbors and bounds. Per-column extremes, poisoned tails, zero point, signed ties, both saturations and inverted clamp. Seed Y before partial updates. | Compare Y lanes and untouched records, signed parameters, wide arithmetic, zero masked lanes and exact T. Validate wrap helper with synthetic values in Python. | MEM-001–002, NUM-001–002, NUM-010–014, NUM-072, TIM-011, OBS-001 | 10 |
| T09 | LINEAR | Check packing, chunks and aliases | A.2, S edges, kb=1–4, slot limits, dst at each source chunk, column-specific bias and extreme scales. | Compare all affected bytes, untouched guards, alias results and T. | MEM-003–004, NUM-020–021, NUM-070–072, TIM-011, OBS-002 | 10 |
| T10 | ATTN | Check online tiles, masking, LUT and stats | A.3–A.5, causal/noncausal, S and valid around PAR and max. Increasing/equal/decreasing tile max, score saturation, E offsets 0–543, 544 and max difference, Q alias and poisoned unused keys. Prime stats tail with prior ATTN. | Compare destination, complete stats including reserved bits and unchanged tail, and T. Check stats unchanged by non-ATTN. | MEM-003, MEM-005–006, NUM-030–037, NUM-070–072, TIM-011, OBS-003 | 10 |
| T11 | ADD, LN and GELU | Exhaust tractable arithmetic and alias cases | A.6–A.8, all 256 signed GELU inputs, b around abs limits and extrema, polynomial signs, ADD ties with two coefficients, LN zero/large variance and exact/inexact roots. Run in-place variants. | Compare all output lanes, guards, stats retention, saturation and T. | MEM-004, MEM-006, NUM-040, NUM-050–052, NUM-060–061, NUM-070–072, TIM-011 | 10 |
| T12 | Reset | Check phase cancellation and retention | Initial/idle reset, blocked host response, each DMA channel phase, each compute opcode at start/interior/end offsets, queued FENCE and error latch. Co-reset memory. | Reset outputs, register defaults, first-cycle request, no stale work, idle retention, successful reinit after busy reset. | RST-001–005, REG-004, CON-004 | 10 |
| T13 | Soak | Stress the entire command stream | Long corner-biased random-lite mixes. Cover legal ordered opcode pairs. Insert barriers at cross-engine dependencies and delay every applicable channel. | Compare every event and memory image. Verify reproducibility and report holes. | QUE-001–008, DMA-001–010, TIM-001–023 | 10 |
| T14 | MNIST | Run Appendix B | Train and quantize 784-64-10 MLP. Run 64 images with ARR-specific packing and 15-step schedule. | Bit-exact hidden values and scores. Accuracy informational. | Appendix B, OBS-001 | 1 |
| T15 | Transformer | Run Appendix C | Seed S=64 tensor, weights and parameters. Execute all 18 operations with listed source/destination/weight slots. | Compare intermediate tensors, stats and final output. Check total T=22016 at PAR=8 and independently compute PAR=16. | Appendix C, OBS-002–004 | 1 |

## 5. Assertion plan

Sample preponed rising-edge ports. Derive checker state from recorded handshakes. Count enabled antecedents, success and failure, and list vacuous assertions. Deliberately disable normal protocol checks during reset and check reset directly.

| Assertion | Property | Requirements |
|---|---|---|
| A01 | AWREADY and WREADY match joint acceptance with no B pending. | TIM-001 |
| A02 | Accepted write produces BVALID at c+1. BVALID persists through handshake and occurs only for an accepted write. | TIM-002 |
| A03 | ARREADY matches acceptance with no R pending. | TIM-003 |
| A04 | Accepted read produces RVALID at c+1. RVALID persists through handshake and occurs only for an accepted read. | TIM-004 |
| A05 | B and R stalled payloads stable through handshake. | TIM-005 |
| A06 | Expected B/R response and pre-edge CSR data, including read/write collisions and status from port history. | REG-001–006, TIM-004, TIM-014, ERR-001–007, ERR-011, ERR-014–015, RST-002 |
| A07 | AR/AW/W valid and payload stable under stalls. | DMA-009 |
| A08 | Master address alignment, size, type, max length and 4 KB boundary. | DMA-003–004 |
| A09 | Master direction, address/length/order against command, one outstanding burst and no traffic without eligible DMA. | DMA-002, DMA-004, DMA-007, DMA-010, TIM-020, ERR-010 |
| A10 | W starts after AW. Exact WLAST and byte mask by beat. | DMA-005, DMA-008 |
| A11 | Busy and idle consistent with eligible work, status snapshot agrees with pins. | REG-004, REG-006, QUE-002 |
| A12 | FIFO issue, runtime compute interval, continuous next issue, queue levels and retire counts from port history. | QUE-001–002, QUE-005–006, TIM-010–012, TIM-014, TIM-021, ERR-012–013 |
| A13 | Paired FENCE admission and retirement on first eligible cycle with both busy pins low. Followers issue no earlier than next cycle. | QUE-003–004, TIM-013–014 |
| A14 | DMA busy through final handshake, no residual traffic, immediate next ready command and bounded progress. | QUE-008, TIM-020–023 |
| A15 | Known control after reset and payload when valid. Check WDATA only where WSTRB is asserted. | §3, NUM-072 |
| A16 | Failing burst drains, next cycle flushes, status latches first error, issued compute finishes and CTRL clears. | ERR-010–015 |
| A17 | Reset drives specified outputs low and first eligible cycle accepts an otherwise valid transaction. | RST-001–004, TIM-001, TIM-003 |
| A18 | External responder resets with DUT and presents no stale active response. | RST-005 |

## 6. Coverage plan

Every applicable bin shall reach 100% in both configurations. Coverage counters shall reflect observed stimulus and completed comparisons. Export all missing bins with reasons.

| Group | Mandatory bins and crosses |
|---|---|
| G01 | Register x access x validity, all offset classes, all strobes, reserved flags and PUSH retention. |
| G02 | AW/W arrival ordering, AR overlap x same/different offset, B/R stalls 0/1/multiple, snapshot and first-edge access. |
| G03 | Every opcode, queue x levels 0–16, fill/drain, simultaneous retirements, FENCE x busy pair x head relation, post-barrier followers. |
| G04 | Each T formula x configuration x input shape, isolated and continuous busy, issue, retire and QLEVEL/DONE snapshot transitions. |
| G05 | Legal direction x memory x record boundary x byte lanes, every beat count, 4 KB before/on/across, length splits, both strides x zero/overlap/adjacent/gap, stalls x channel. |
| G06 | Invalid predicate, legal neighbor, competing priority predicates, either/both queues full, response x direction x burst position, read beat position, same-edge PUSH and CTRL clear/recovery. |
| G07 | DMA direction x compute opcode x issue order x configuration, separated versus safe concurrency, fair progress. |
| G08 | SA dimensions x ARR boundary, masked lane classes, per-column parameter extrema, ties, saturation, inverted clamp, A.1. |
| G09 | VU packing, LINEAR kb/slot boundaries, alias offsets, parameters, S and guards, A.2. |
| G10 | ATTN causal x PAR edge, tile max changes, every E offset 0–543 plus cutoff classes, stats fields, Q alias, A.3–A.5. |
| G11 | ADD/LN/GELU x input/output sign/extrema/ties, zero variance, roots, all GELU x bytes, polynomial signs, alias, A.6–A.8. |
| G12 | Reset x initial/idle/AXI4-Lite/AXI stage/engine opcode/FENCE/error, first access, retention and recovery. |
| G13 | All legal ordered command pairs, command x configuration x applicable input class, long-run workload. |
| G14 | MNIST command steps, hidden and final tensors, both ARR packings. |
| G15 | Transformer steps, output/stats comparisons, PAR-specific timing. |
| G16 | Simulator x config build/lint, DV technology audit and coverage availability. |

| Exclusion or limitation | Reason |
|---|---|
| Arbitrary start x end lane pairs | Row bytes are multiples of 8. Only end=(start+7) mod 8 is reachable. |
| Write error beat position | One BRESP per write burst. All write burst positions are covered. |
| SA accumulator wrap at DUT ports | K*128*128 is at most 12,845,056. Check signed32 wrap separately in Python. |
| DONE_CNT wrap at DUT ports | Requires 2^32 retirements from reset with no preload port. Qualify modulo arithmetic in Python and record the port-only runtime limitation. |
| Failed DMA and busy-reset destination data | Contents undefined by §9.2 and RST-004. Verify control/restart and reload known data. |
| QUE-007 conflicts | Data undefined. Apply only applicable protocol properties if such a scenario is exercised. |
| Direct internal state, reset wiring, synthesis | Use port history, reset offsets, retained data and lint. Internal stage identity, equal-value writes to hidden records, dependency checks without observable effects, and reset wiring lack visible ports. Synthesis is outside §1.2. |

## 7. Reference model

| Area | Directive |
|---|---|
| Arithmetic | Use Python integers, stated signed wrap, exact RNE, literal LUT, integer square root, floor division, saturation and ordered clamp. |
| Control | Use an independent sampled Python model for acceptance priority, two FIFOs, issue and retire cycles, FENCE, modulo DONE_CNT and bus-error effects. Supply the last busy DMA cycle from observations when cross-validating. |
| Data movement | Encode commands and records from §§5–6. Model ordered DMA geometry and byte images separately from DUT timing. Track initialized and undefined bytes. |
| Cross-validation | Check all Appendix A examples, hand-derived signed ties and masks, widened NumPy dot products as sanity, and pytest properties for rounding, packing and DMA geometry. |
| Vectors | Record test/config/seed, port stimulus, expected data, guard regions and computed T. Validate input file format and bounds. |

## 8. Cycle mapping and worked example

| Sampling point | Rule |
|---|---|
| Driver | Drive at negedge N(c), preceding posedge E(c) by 5 ns. |
| Scoreboard | Sample at N(c)+2 ns after settling, before the edge updates registers. Attribute the snapshot to c. Updates from E(c) first appear in snapshot c+1. |
| SVA | Sample preponed at E(c). Same-cycle checks use overlapped implication. Check c+1 with `|=>` or `|-> ##1`. Track dynamic compute latency with a cycle counter. |
| DMA | Use ordering, handshakes and applicable bounds. No fixed cycle expectation. |

For §8.3, M=K=N=ARR=8 gives KT=NT=1 and R=8. T = 9 + (1+8+16) + (8+3) = 45. Assume no follower.

| c | N(c) | TB observation | E(c) | Expected |
|---|---|---|---|---|
| 0 | 95 ns | 97 ns | 100 ns | PUSH accepted, cu_busy=0. |
| 1 | 105 ns | 107 ns | 110 ns | BVALID=1 one sample later. Issue with cu_busy=1, age 0. |
| 2–46 | 115–555 ns | 117–557 ns | 120–560 ns | cu_busy=1, age 1–45. Queue decrement from issue first appears at c=2. |
| 47 | 565 ns | 567 ns | 570 ns | cu_busy=1 at age T+1=46. Completion increments DONE_CNT at E47. |
| 48 | 575 ns | 577 ns | 580 ns | cu_busy=0 at age T+2=47. New DONE_CNT visible. |

The equivalent literal SVA sequence for this isolated example is `busy[*47] ##1 !busy` starting at E1. The production checker shall compare sampled ages and accept a continuous busy interval when the next compute issues at age T+2.

## 9. Regression and sign-off

| Item | Directive |
|---|---|
| Targets | Provide compile, run, regress, golden, cov, report, selfcheck, lint, ci and clean. CI shall run golden, lint, checker qualification, regression, traceability and report. |
| Execution | Use `make ci` for sign-off and `make run TEST=T05 SEED=1 CFG=arr8` for replay. Run simulators outside the source tree. Support TEST, CFG, SEED, SEEDS, +VERBOSE and +WAVE. Resume only passing tuples tied to the same committed RTL and unchanged DV inputs. Use per-test and global watchdogs. Rerun failing tuples with waves and retain the original failure status. |
| Result | Require clean return and ALL TESTS PASSED. Treat TEST FINISHED WITH, TIMEOUT, missing pass marker and assertion failure as failures. Include test, seed, config, index, cycle, expected, observed and spec section in mismatches. |
| Checker qualification | Deliberately corrupt each comparison category and every assertion using checker inputs. Verify detection and antecedent activation without modifying or stubbing DUT. |
| Traceability | Check requirements against spec codes. Validate links and bidirectional equivalence of mandatory plan coverage groups and sign-off list. |
| Report | Generate summary.md with all tuples, assertion counts, total/per-group bins, holes/reasons, open/closed bugs and limitations. |
| Closure | Require both configurations clean and complete, all required bins hit or explicitly excluded, each assertion exercised, both demos bit-exact and all open findings dispositioned. Report code coverage summary and unexplained holes. |
| Bugs | Put spec-confirmed RTL defects in local BUG-NNN reports. Retest the original tuple and full regression after correction. Fix and record DV defects without disabling a test. |

## 10. Risks, assumptions and open points

| Reference | Point | Treatment |
|---|---|---|
| §9.1 and §9.2 ERR-014 | The pre-edge error pin is clear and the failing burst terminates on the PUSH edge. Specify whether an invalid command or a full target queue gets OKAY and discard, or SLVERR with the corresponding REJECT update. | T06 checks an otherwise admissible FENCE on this edge. It verifies OKAY, queue flush and the completion count. The invalid-command and full-queue collisions have no pass/fail test pending clarification. |
| §8.3, §9.2 | A compute command issued in the failing DMA response cycle must complete. | Check same-edge issue and already-active cases with independent source records. |
| §3.2, §9.3 | Release reset in the negedge drive window for a stable high value at the first eligible rising edge. | Test first-cycle access and asynchronous output clear separately. |
| §§4, 7.1, 7.6, 11 | Direct observation limits include DONE wrap, SA wrap, internal phases and reset wiring. In a continuous DMA busy interval the exact retire edge can be ambiguous until the next observable burst or CSR snapshot. | Record exclusions listed in §6. |
| Appendix B | Input selection, training parameters and weight external strides are workload details. | Record chosen values, use deterministic seeds and compare bit-exact DUT bytes. Report dataset acquisition failures. |
| Appendix C | Weights, input and scaling parameters are workload choices. | Record chosen values. Check the listed slots, sequence and timing. |
| §§11–12 | DUT regression needs the source file list and a working simulator license. | Record environment blockers and keep DUT sign-off pending when an input is unavailable. |
