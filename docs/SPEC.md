# Mini NPU (`npu_top`)

| Field | Value |
|---|---|
| Document ID | NPU-SPEC |
| Version | 1.1 |
| Date | 2026-12-30 |
| Status | FROZEN |
| Audience | RTL design engineer, design verification (DV) engineer |

| Version | Date | Change |
|---|---|---|
| 1.0 | 2026-12-29 | Initial frozen specification. |
| 1.1 | 2026-12-30 | ERR-014: define the precedence against a `PUSH` rejected by section 9.1. |

Any change requires a version bump and a new history row.

## 1. Introduction

### 1.1 Purpose
This document specifies a small neural processing unit. A host pushes commands through AXI4-Lite. A DMA engine moves data over an AXI4 master port. Two compute cores run integer matrix and vector operations.

### 1.2 Scope
Synthesizable SystemVerilog RTL and simulation only. Synthesis, timing analysis, FPGA, PPA and backend work are not in scope.

### 1.3 References
AMBA AXI and ACE Protocol Specification (AXI4 and AXI4-Lite).

### 1.4 Conventions
- "shall", "shall not", "should" and "may" are used as defined in RFC 2119.
- Bit 0 is the least significant bit. Byte lane `i` of a record or bus word is bits `[8i+7 : 8i]`.
- Multi-byte fields are little-endian. INT8 values are two's complement.
- `floor(x)` rounds toward minus infinity. `ceil(x)` rounds toward plus infinity.
- `RNE(v, n)` is `v / 2^n` rounded to the nearest integer, ties to even, also for negative `v`. `RNE(v, 0) = v`.
- `sat8(v)` clamps to [-128, 127]. `sat16(v)` clamps to [-32768, 32767].
- Requirement codes are stable. A removed requirement is marked "removed" and its code is not reused.
- This document is the only source of truth for arbitration. Sections marked "informative" are not requirements.

### 1.5 Definitions

| Term | Meaning |
|---|---|
| SA | Systolic array core (GEMM) |
| VU | Vector unit (LINEAR, ATTN, ADD, LN, GELU) |
| Compute | SA and VU together. They never run at the same time |
| Record | Unit of internal memory addressing for DMA |
| Issue cycle | First cycle in which a queued command is being executed |
| Slot | One 64-row x 64-byte tensor in VU tensor memory |
| Weight slot | One 64 x 64 INT8 matrix in VU weight memory, stored by column |
| Burst, beat | As in AXI4. One beat carries 8 bytes |

## 2. Overview

- One command port: AXI4-Lite registers.
- One DMA queue and one compute queue. They run in parallel. `FENCE` orders them.
- DMA: 2D transfers with stride, byte-aligned external addresses.
- SA: weight-stationary INT8 GEMM with bias, requantization and clamp.
- VU: 64-lane INT8 operations for one transformer block.
- No interrupt. The host polls `STATUS` or watches the status pins.

## 3. Interface

### 3.1 Parameters

| Parameter | Default | Constraint |
|---|---|---|
| `ARR` | 8 | SA dimension. Shall work for 8 and 16 |
| `PAR` | 8 | VU parallelism. Shall work for 8 and 16 |

The verified configurations are `arr8` (`ARR` = 8, `PAR` = 8) and `arr16` (`ARR` = 16, `PAR` = 16).

Fixed values: SA limits M <= 64, K <= 784, N <= 64; SA accumulator block of 16 rows; queue depth 16 per queue.

### 3.2 Clock and reset

| Port | Dir | Width | Description |
|---|---|---|---|
| `clk` | in | 1 | All sequential logic uses the rising edge |
| `rst_n` | in | 1 | Active-low. Asynchronous assert, de-assert synchronous to `clk` |

### 3.3 AXI4-Lite slave

| Port | Dir | Width |
|---|---|---|
| `s_axil_awvalid`, `s_axil_awready` | in, out | 1 |
| `s_axil_awaddr` | in | 8 |
| `s_axil_wvalid`, `s_axil_wready` | in, out | 1 |
| `s_axil_wdata` | in | 32 |
| `s_axil_wstrb` | in | 4 |
| `s_axil_bvalid`, `s_axil_bready` | out, in | 1 |
| `s_axil_bresp` | out | 2 |
| `s_axil_arvalid`, `s_axil_arready` | in, out | 1 |
| `s_axil_araddr` | in | 8 |
| `s_axil_rvalid`, `s_axil_rready` | out, in | 1 |
| `s_axil_rdata` | out | 32 |
| `s_axil_rresp` | out | 2 |

### 3.4 AXI4 master

| Port | Dir | Width |
|---|---|---|
| `m_axi_awvalid`, `m_axi_awready` | out, in | 1 |
| `m_axi_awaddr` | out | 32 |
| `m_axi_awlen` | out | 8 |
| `m_axi_awsize` | out | 3 |
| `m_axi_awburst` | out | 2 |
| `m_axi_wvalid`, `m_axi_wready` | out, in | 1 |
| `m_axi_wdata` | out | 64 |
| `m_axi_wstrb` | out | 8 |
| `m_axi_wlast` | out | 1 |
| `m_axi_bvalid`, `m_axi_bready` | in, out | 1 |
| `m_axi_bresp` | in | 2 |
| `m_axi_arvalid`, `m_axi_arready` | out, in | 1 |
| `m_axi_araddr` | out | 32 |
| `m_axi_arlen` | out | 8 |
| `m_axi_arsize` | out | 3 |
| `m_axi_arburst` | out | 2 |
| `m_axi_rvalid`, `m_axi_rready` | in, out | 1 |
| `m_axi_rdata` | in | 64 |
| `m_axi_rresp` | in | 2 |
| `m_axi_rlast` | in | 1 |

There are no ID, lock, cache, protection or QoS signals.

### 3.5 Status pins

| Port | Dir | Width | Description |
|---|---|---|---|
| `cu_busy` | out | 1 | A compute command is executing |
| `dma_busy` | out | 1 | A DMA command is executing |
| `err` | out | 1 | A bus error is latched |

## 4. Register map

| Offset | Name | Access | Content |
|---|---|---|---|
| 0x00 | `ID` | RO | `0x4E505531` |
| 0x04 | `CTRL` | WO | bit 0: 1 = clear error |
| 0x08 | `STATUS` | RO | [0] idle, [1] err, [2] cu_busy, [3] dma_busy, [5:4] response code of the bus error, [6] 1 = error on write channel |
| 0x0C | `ERR_ADDR` | RO | `AxADDR` of the failing burst |
| 0x10 | `REJECT` | RO | [1:0] last rejection: 0 none, 1 error latched, 2 invalid command, 3 queue full |
| 0x14 | `QLEVEL` | RO | [4:0] DMA queue level, [12:8] compute queue level |
| 0x18 | `DONE_CNT` | RO | Completed commands, 32 bits, wraps |
| 0x20-0x30 | `CMD0`-`CMD4` | RW | Command fields |
| 0x34 | `PUSH` | WO | A write pushes the command in `CMD0`-`CMD4`. Write data is ignored |

Unlisted bits read as 0.

| Code | Requirement |
|---|---|
| REG-001 | A write with `wstrb != 4'hF`, to a read-only offset, to an unmapped offset or to an address that is not 4-byte aligned shall respond `SLVERR` (2'b10) and change nothing. |
| REG-002 | A read of a write-only, unmapped or unaligned address shall respond `SLVERR` with `rdata = 0`. |
| REG-003 | All other accesses shall respond `OKAY`, except a rejected `PUSH` (section 9.1). |
| REG-004 | `idle` shall be 1 exactly when both queues are empty, `cu_busy = 0` and `dma_busy = 0`. |
| REG-005 | `CMD0`-`CMD4` shall keep their values after a `PUSH`, accepted or rejected. |
| REG-006 | `err` pin and `STATUS[1]` shall have the same value. `cu_busy` and `dma_busy` pins shall match `STATUS[2]` and `STATUS[3]`. |

## 5. Internal memories

| Code | Memory | Bytes per record | Record index | Records | DMA |
|---|---|---|---|---|---|
| 0 | SA_A | ARR | `m*(784/ARR) + kt` | `64*(784/ARR)` | LOAD |
| 1 | SA_W | ARR | `k*(64/ARR) + nt` | `784*(64/ARR)` | LOAD |
| 2 | SA_P | 16 | `n` | 64 | LOAD |
| 3 | SA_Y | ARR | `m*(64/ARR) + nt` | `64*(64/ARR)` | STORE |
| 4 | VU_T | 64 | `slot*64 + row` | 1024 | LOAD, STORE |
| 5 | VU_W | 64 | `wslot*64 + n` | 1024 | LOAD |
| 6 | VU_P | 8 | `pset*64 + n` | 1024 | LOAD |
| 7 | VU_ST | 8 | `row` | 64 | STORE |

| Code | Requirement |
|---|---|
| MEM-001 | SA_A lane `i` shall be `A[m][kt*ARR+i]`. SA_W lane `i` shall be `W[k][nt*ARR+i]`. SA_Y lane `i` shall be `Y[m][nt*ARR+i]`. |
| MEM-002 | SA_P: bytes 0-3 `bias[n]` (signed 32), bytes 4-7 `mult[n]` (bits [30:0]; bit 31 ignored), byte 8 bits [5:0] `shift[n]`. Other bits are ignored. |
| MEM-003 | VU_T lane `d` shall be `T[slot][row][d]`. VU_W record `{wslot, n}` lane `k` shall be `W[wslot][k][n]`. |
| MEM-004 | VU_P: bytes 0-1 `gamma` (signed 16), bytes 4-7 `bias` (signed 32). Bytes 2-3 are ignored. |
| MEM-005 | VU_ST: bytes 0-1 `m` (signed 16), bytes 4-7 `l` (bits [21:0]). All other bits shall read as 0. |
| MEM-006 | VU_ST shall be written only by ATTN. |

## 6. Commands, queues and DMA

### 6.1 Command encoding

`CMD0[3:0]` is the opcode. Fields that an opcode does not use have no effect.

| Opcode | Command | Queue |
|---|---|---|
| 0 | FENCE | both |
| 1 | LOAD | DMA |
| 2 | STORE | DMA |
| 3 | GEMM (SA) | compute |
| 4 | LINEAR | compute |
| 5 | ATTN | compute |
| 6 | ADD | compute |
| 7 | LN | compute |
| 8 | GELU | compute |

LOAD and STORE:

| Word | Fields |
|---|---|
| CMD0 | [6:4] memory code, [31:16] first record `rec` |
| CMD1 | external byte address `ext_addr` |
| CMD2 | external stride in bytes `ext_stride` (unsigned) |
| CMD3 | [15:0] records per row `nrec`, [31:16] rows `nrow` |
| CMD4 | [15:0] internal stride in records `int_stride` |

GEMM:

| Word | Fields |
|---|---|
| CMD1 | [15:0] M, [31:16] K |
| CMD2 | [15:0] N, [23:16] `out_zp` (signed) |
| CMD3 | [7:0] `act_min` (signed), [15:8] `act_max` (signed) |

VU commands (all fields unsigned):

| Word | Fields |
|---|---|
| CMD0 | [10:4] S, [11] causal, [15:12] src_a, [19:16] src_b, [23:20] src_c, [27:24] dst, [31:28] wsel |
| CMD1 | [2:0] kb, [7:4] psel, [13:8] shift, [31:16] mult |
| CMD2 | [15:0] mult_b, [25:16] gelu_b |
| CMD3 | [19:0] gelu_k |

### 6.2 Queues and FENCE

| Code | Requirement |
|---|---|
| QUE-001 | The DMA queue and the compute queue shall each hold up to 16 entries and execute in push order, one command at a time. |
| QUE-002 | The two queues shall execute independently of each other. |
| QUE-003 | A FENCE shall be entered into both queues by one `PUSH`. |
| QUE-004 | A FENCE retires when it is at the head of both queues and neither a DMA nor a compute command is executing. It leaves both queues together. No command behind it shall be issued before it retires. |
| QUE-005 | `DONE_CNT` shall increase by 1 for each completed DMA command, compute command and FENCE. |
| QUE-006 | The DUT shall not check data dependencies. |
| QUE-007 | Results are undefined if a DMA command and a compute command, not separated by a FENCE, access the same record of the same memory and at least one of them writes. |
| QUE-008 | A DMA command that runs concurrently with compute and does not meet QUE-007 shall give the same data as if it ran alone, and shall not change any compute result or compute latency. |

### 6.3 DMA transfer

Row `r` (`0 <= r < nrow`) moves `nrec * record_bytes` bytes between external byte address `ext_addr + r*ext_stride` and records `rec + r*int_stride .. rec + r*int_stride + nrec - 1`.

| Code | Requirement |
|---|---|
| DMA-001 | LOAD shall copy external bytes to internal records. STORE shall copy internal records to external bytes. Byte order is preserved. |
| DMA-002 | Rows shall be processed one at a time in ascending order. When rows overlap, the later row wins. |
| DMA-003 | Every `AxADDR` shall be a multiple of 8. `AxSIZE` shall be 3 and `AxBURST` shall be INCR (2'b01). |
| DMA-004 | For each row, with first byte address `A` and length `L`, the bursts shall cover the 8-byte words from `A & ~7` to `(A+L-1) & ~7`. Each burst length in beats shall be `min(words left in the row, 16, words left before the next 4096-byte boundary)`. `AxLEN` is beats minus 1. |
| DMA-005 | In STORE, `wstrb` bits shall be 1 exactly for bytes that belong to the row. |
| DMA-006 | In LOAD, read bytes outside the row shall be discarded. |
| DMA-007 | At most one burst shall be outstanding. A new `ARVALID` shall not rise before the previous `RLAST` handshake. A new `AWVALID` shall not rise before the previous B handshake. |
| DMA-008 | `WVALID` of a burst shall not rise before the AW handshake of that burst. `WLAST` shall be 1 exactly on the last beat. |
| DMA-009 | `ARVALID`, `AWVALID` and `WVALID` shall stay 1, with stable payload, until the matching `READY`. |
| DMA-010 | LOAD shall use only the read channels. STORE shall use only the write channels. |

`ext_stride = 0` and `int_stride = 0` are legal.

Example: a LOAD of one 16-byte row from `0x1FFD` issues `ARADDR = 0x1FF8, ARLEN = 0` (3 bytes used), then `ARADDR = 0x2000, ARLEN = 1` (13 bytes used). A STORE to the same bytes drives `wstrb` = `0xE0`, then `0xFF`, then `0x1F`.

## 7. Compute operations and numerics

| Code | Requirement |
|---|---|
| NUM-001 | All tensor and weight elements are INT8. |
| NUM-002 | All intermediate results shall be exact, except the stated wrap of the SA accumulator. Precision is lost only in `floor`, `RNE`, `sat8`, `sat16` and the SA clamp. |

### 7.1 GEMM (SA)

M x K matrix A times K x N matrix W gives M x N matrix Y.

| Code | Requirement |
|---|---|
| NUM-010 | `acc[m][n] = sum over k < K of A[m][k]*W[k][n]`, wrapped to signed 32 bits (two's complement). |
| NUM-011 | `y = RNE((acc[m][n] + bias[n]) * mult[n], shift[n])`, computed without overflow (66 signed bits are sufficient). |
| NUM-012 | `Y[m][n] = min(max(sat8(y + out_zp), act_min), act_max)`. The max is applied first. |
| NUM-013 | A lanes with index `>= K`, and W elements with `k >= K` or column `>= N`, shall count as 0 whatever the memory holds. |
| NUM-014 | In every SA_Y record written, lanes with column `>= N` shall be 0. Records with `m >= M` or `nt >= ceil(N/ARR)` shall not change. |

### 7.2 LINEAR

Operands are the S rows of VU tensor slots.

| Code | Requirement |
|---|---|
| NUM-020 | `acc[n] = bias[psel][n] + sum over j < kb and k < 64 of T[src_a+j][i][k] * W[wsel+j][k][n]`. |
| NUM-021 | `dst[i][n] = sat8(RNE(acc[n]*mult, shift))` for `n = 0..63`. |

### 7.3 ATTN

Q is slot `src_a`, K is slot `src_b`, V is slot `src_c`.

| Code | Requirement |
|---|---|
| NUM-030 | Each row `i` shall start with `m = -32768`, `l = 0`, `acc[d] = 0`. |
| NUM-031 | Row `i` uses keys `j < valid`, with `valid = i+1` if causal = 1, else S. |
| NUM-032 | Keys shall be processed in `ceil(valid/PAR)` tiles in ascending order. Keys `j >= valid` shall not contribute. |
| NUM-033 | Each tile shall apply the steps below in order. |
| NUM-034 | After the last tile, `rc = floor(2^36 / l)` and `dst[i][d] = sat8(RNE(acc[d]*rc, 36))`. |
| NUM-035 | After the last tile, `(m, l)` shall be written to VU_ST record `i`. Records `>= S` shall not change. |

Steps of one tile:

1. `score[j] = sum over d of Q[i][d]*K[j][d]`
2. `x[j] = sat16(RNE(score[j]*mult, shift))`
3. `m_new = max(m, max over j of x[j])`
4. `r = E(m_new - m)`
5. `e[j] = E(m_new - x[j])`
6. `l = RNE(l*r, 15) + sum over j of e[j]`
7. `acc[d] = RNE(acc[d]*r, 15) + sum over j of e[j]*V[j][d]`
8. `m = m_new`

| Code | Requirement |
|---|---|
| NUM-036 | `E(u)` for `u >= 0`: `ip = floor(u/32)`, `fp = u mod 32`. `E = 0` if `ip >= 17`, else `E = RNE(LUT[fp], ip)`. |
| NUM-037 | `LUT` shall hold the values of the table below. |

| fp | LUT | fp | LUT | fp | LUT | fp | LUT |
|---|---|---|---|---|---|---|---|
| 0 | 32768 | 8 | 27554 | 16 | 23170 | 24 | 19484 |
| 1 | 32066 | 9 | 26964 | 17 | 22674 | 25 | 19066 |
| 2 | 31379 | 10 | 26386 | 18 | 22188 | 26 | 18658 |
| 3 | 30706 | 11 | 25821 | 19 | 21713 | 27 | 18258 |
| 4 | 30048 | 12 | 25268 | 20 | 21247 | 28 | 17867 |
| 5 | 29405 | 13 | 24726 | 21 | 20792 | 29 | 17484 |
| 6 | 28774 | 14 | 24196 | 22 | 20347 | 30 | 17109 |
| 7 | 28158 | 15 | 23678 | 23 | 19911 | 31 | 16743 |

Informative bounds: `|score| <= 2^20`; `l` is 32768 to 2^21 after the first tile; attention `acc` fits 30 signed bits.

### 7.4 ADD, LN, GELU

| Code | Requirement |
|---|---|
| NUM-040 | ADD: `dst[i][d] = sat8(RNE(A[i][d]*mult + B[i][d]*mult_b, shift))`, A = slot `src_a`, B = slot `src_b`. |
| NUM-050 | LN, row `x` of slot `src_a`: `sum = sum of x[d]`, `c[d] = 64*x[d] - sum`, `var = sum of c[d]^2`. |
| NUM-051 | LN: `r = floor(sqrt(var*256))`; `rc = floor(2^36/r)`, and `rc = 0` if `r = 0`. |
| NUM-052 | LN: `z[d] = RNE(c[d]*rc, 19)`; `dst[i][d] = sat8(RNE(z[d]*gamma[psel][d] + bias[psel][d], shift))`. |
| NUM-060 | GELU, element `x` of slot `src_a`: `a = min(abs(x), gelu_b)` with `abs(-128) = 128`; `p = gelu_k - (gelu_b - a)^2`, which may be negative. |
| NUM-061 | GELU: `y = x*(gelu_k + sign(x)*p)` with `sign(0) = 0`; `dst = sat8(RNE(y*mult, shift))`. |

### 7.5 Destinations

| Code | Requirement |
|---|---|
| NUM-070 | A VU command shall write only rows `i < S` of slot `dst`. No other tensor record shall change. |
| NUM-071 | LINEAR, ADD, LN and GELU shall be correct when `dst` is also a source slot. ATTN shall be correct when `dst = src_a`. |
| NUM-072 | Unknown contents of records that a command does not need (masked SA lanes, VU rows `>= S`, keys `j >= valid`) shall not reach any result. |

### 7.6 Microarchitecture (informative)

Internal signals are not an interface and are not verified directly.

SA:
- ARR x ARR weight-stationary PEs. Activations flow right, partial sums flow down. Each PE holds an active and a shadow weight.
- Triangular skew on the inputs and deskew on the outputs.
- Accumulator bank of 16 rows x ARR columns x 32 bits.
- Three-stage post-processing pipeline, one row per cycle.
- Loop order: row block `mb` (outer), output tile `nt`, K tile `kt`, row `m` (inner). `KT = ceil(K/ARR)`, `NT = ceil(N/ARR)`, `R = min(16, M - 16*mb)`.

| SA state | Cycles | Action |
|---|---|---|
| LOAD_W | ARR+1 | First weight tile into shadow registers |
| SWAP | 1 | Shadow to active |
| STREAM | R + 2*ARR | Feed A rows, accumulate, prefetch next weight tile |
| POST | R + 3 | After the last `kt` of each `(mb, nt)`: requantize and write Y |

VU:
- `PAR` dot-product units of 64 multipliers, one attention update unit, one sequential divider (37 cycles), one integer square root (20 cycles).

| Operation | Cycles per row | Phases |
|---|---|---|
| LINEAR | `kb*(1 + 64/PAR) + 2` | per chunk: read, multiply-accumulate; then bias and multiply, write |
| ATTN | `40 + 4*ceil(valid/PAR)` | read Q; 4 per tile; divide; multiply; write |
| ADD | 3 | read, compute, write |
| LN | 62 | read, statistics, 20 square root, 37 divide, z, affine, write |
| GELU | 4 | read, polynomial, multiply, write |

## 8. Timing

### 8.1 Cycle numbering and sampling

- A signal "in cycle c" is its value at the rising edge that ends cycle c. All ports use this convention.
- **At each rising edge, sample all ports before any register updates caused by that edge. A request sampled at edge E produces a response sampled at edge E+L.**
- "Sampled at edge E" is the value just before edge E.
- The testbench and SVA shall sample values before the edge (mid-cycle negedge, or preponed values).
- Cycle numbers are defined by this section. They shall not be inferred from waveforms.

### 8.2 AXI4-Lite

| Code | Requirement |
|---|---|
| TIM-001 | `awready` and `wready` shall be 1 exactly in cycles where `rst_n = 1`, `awvalid = 1`, `wvalid = 1` and `bvalid = 0`. Such a cycle is an accepted write. |
| TIM-002 | For a write accepted in cycle c, `bvalid` shall be 1 from cycle c+1 until and including the cycle of `bready = 1`. |
| TIM-003 | `arready` shall be 1 exactly in cycles where `rst_n = 1`, `arvalid = 1` and `rvalid = 0`. Such a cycle is an accepted read. |
| TIM-004 | For a read accepted in cycle c, `rvalid` shall be 1 from c+1 until and including the cycle of `rready = 1`. `rdata` is the register value in cycle c, before updates at that edge. |
| TIM-005 | `bresp`, `rresp` and `rdata` shall be stable while their `valid` is 1. |

Reads and writes are independent. A register written in cycle c has its new value from cycle c+1.

### 8.3 Issue and compute latency

| Code | Requirement |
|---|---|
| TIM-010 | A queued command is issued in the first cycle in which it is at the head of its queue, was accepted in an earlier cycle and no command of its engine is executing. |
| TIM-011 | A compute command issued in cycle i with latency T shall hold `cu_busy = 1` in cycles i to i+T+1. It is complete at the end of cycle i+T+1. |
| TIM-012 | If the next compute command is ready, it shall be issued in cycle i+T+2 and `cu_busy` stays 1. |
| TIM-013 | A FENCE takes exactly one cycle, the first cycle in which QUE-004 is met. `cu_busy` and `dma_busy` are 0 in that cycle. A command behind it may be issued in the next cycle. |
| TIM-014 | `DONE_CNT` and `QLEVEL` update at the edge that ends the completing or issuing cycle. A queue entry leaves its level at the end of its issue cycle. |

| Command | T |
|---|---|
| GEMM | `(ARR+1) + sum over mb of [ NT*KT*(1+R+2*ARR) + NT*(R+3) ]` |
| LINEAR | `S*(kb*(1+64/PAR) + 2)` |
| ATTN | `sum over i < S of (40 + 4*ceil(valid_i/PAR))` |
| ADD | `3*S` |
| LN | `62*S` |
| GELU | `4*S` |

Example: GEMM with M = K = N = 8, ARR = 8, so T = 45. `PUSH` accepted in cycle 0 with everything idle; 10 ns clock.

| Cycle | Edge sampled at | `cu_busy` | Note |
|---|---|---|---|
| 0 | E0, 100 ns | 0 | `PUSH` accepted |
| 1 | E1, 110 ns | 1 | issue cycle, `bvalid = 1` |
| 2 to 46 | E2..E46 | 1 | core computes |
| 47 | E47, 570 ns | 1 | core completion cycle |
| 48 | E48, 580 ns | 0 | idle |

### 8.4 DMA timing

DMA cycle counts are not exact.

| Code | Requirement |
|---|---|
| TIM-020 | `dma_busy` shall be 1 from the issue cycle until a cycle not earlier than the last R or B handshake of the command. When `dma_busy` falls, all internal writes of the command are complete and no AXI activity of it remains. |
| TIM-021 | If the next DMA command is ready, it shall be issued in the cycle after the last busy cycle. |
| TIM-022 | With no compute executing, `ARREADY`, `AWREADY` and `WREADY` always 1, `RVALID` 1 in every cycle from the cycle after the AR handshake until `RLAST`, and `BVALID` in the cycle after the `WLAST` handshake, a DMA command shall be busy for at most `2*beats + 8*bursts + 4*nrow + 16` cycles. |
| TIM-023 | With compute executing, a DMA command shall still complete. |

## 9. Errors and reset

### 9.1 Rejected commands

A `PUSH` is checked in the cycle it is accepted, against the state before that edge. The first matching reason applies.

| Priority | `REJECT` | Condition |
|---|---|---|
| 1 | 1 | `err = 1` |
| 2 | 2 | The command is invalid |
| 3 | 3 | A target queue holds 16 entries (FENCE: either queue) |

| Code | Requirement |
|---|---|
| ERR-001 | A rejected `PUSH` shall respond `SLVERR`, update `REJECT` and have no other effect. |
| ERR-002 | Opcodes 9 to 15 are invalid. |
| ERR-003 | LOAD or STORE is invalid if the memory code does not allow that direction, `nrec = 0`, `nrow = 0`, `rec + (nrow-1)*int_stride + nrec - 1` is not below the record count of the memory, or `ext_addr + (nrow-1)*ext_stride + nrec*record_bytes > 2^32`. |
| ERR-004 | GEMM is invalid if M is not in 1..64, K is not in 1..784 or N is not in 1..64. |
| ERR-005 | A VU command is invalid if S is not in 1..64. |
| ERR-006 | LINEAR is also invalid if `kb` is not in 1..4, `src_a + kb > 16` or `wsel + kb > 16`. |
| ERR-007 | ATTN is also invalid if `dst = src_b` or `dst = src_c`. |

### 9.2 Bus errors

A burst fails if any `rresp[1]` of its beats, or its `bresp[1]`, is 1. Let cycle e be the cycle of its `RLAST` handshake or B handshake.

| Code | Requirement |
|---|---|
| ERR-010 | The DUT shall complete all handshakes of the failing burst and shall start no further burst of that command. |
| ERR-011 | From cycle e+1: `err = 1`, `dma_busy = 0`, both queues empty. `STATUS[5:4]` holds the first failing response code, `STATUS[6]` the direction and `ERR_ADDR` the burst address. |
| ERR-012 | A compute command issued in or before cycle e shall complete normally. |
| ERR-013 | The failed command and discarded entries shall not count in `DONE_CNT`. |
| ERR-014 | A `PUSH` accepted in cycle e with `err = 0` that section 9.1 does not reject responds `OKAY` and its command is discarded. A `PUSH` accepted in cycle e that section 9.1 rejects responds `SLVERR` and updates `REJECT` (ERR-001). |
| ERR-015 | A write of `CTRL` with bit 0 = 1 accepted in cycle c shall give `err = 0`, `STATUS[6:4] = 0` and `ERR_ADDR = 0` from c+1. With `err = 0` it has no effect. |

Destination contents of a failed command are undefined.

### 9.3 Reset

| Code | Requirement |
|---|---|
| RST-001 | While `rst_n = 0`, all `valid` and `ready` outputs, `cu_busy`, `dma_busy` and `err` shall be 0. |
| RST-002 | Reset shall empty both queues, stop all engines and set `CMD0`-`CMD4`, `ERR_ADDR`, `REJECT`, `QLEVEL`, `DONE_CNT` and `STATUS[6:4]` to 0. |
| RST-003 | A reset while idle (REG-004) shall keep the internal memory contents. |
| RST-004 | After a reset while not idle, internal memory contents are undefined. |
| RST-005 | The external AXI memory shall be reset together with the DUT (environment assumption). |

The first rising edge with `rst_n = 1` may accept a register access.

## 10. Controllability and observability

| Code | Feature | Method through the top-level ports |
|---|---|---|
| OBS-001 | SA arithmetic | LOAD A, W, P with chosen values; GEMM; STORE Y |
| OBS-002 | VU arithmetic | LOAD T, W, P; command; STORE T |
| OBS-003 | exp2, maximum, sum | ATTN, then STORE VU_ST |
| OBS-004 | Compute latency | Width of the `cu_busy` pulse, `DONE_CNT` |
| OBS-005 | Burst splitting | Observe the AXI channels |
| OBS-006 | Ordering and concurrency | `cu_busy`, `dma_busy`, `QLEVEL` |
| OBS-007 | Bus errors | Drive `rresp` or `bresp`, read `STATUS`, `ERR_ADDR` |

## 11. Implementation constraints

| Code | Requirement |
|---|---|
| CON-001 | The RTL shall be synthesizable, parameterized and free of unintended latches. |
| CON-002 | The RTL shall compile on Verilator and on Questa Altera Starter FSE, and pass Verilator `-Wall` lint, for both configurations. |
| CON-003 | Verification shall not depend on UVM, `randomize`, `covergroup`, `program` blocks or DPI. |
| CON-004 | Memories and datapath registers need no reset. |

## 12. Acceptance criteria and deliverables

| Deliverable | Acceptance |
|---|---|
| RTL | Top module matches section 3; lint and compile clean for both configurations; basic RTL tests pass |
| DV | Bit-accurate golden model; testbench with an AXI memory model; SVA on ports; every requirement code covered; regression passes for both configurations |
| Demo | MNIST MLP 784-64-10 on SA and one transformer block on VU, bit-exact with the golden model |

Classification accuracy and floating-point comparisons are sanity checks only.

## 13. Out of scope

Processor core, interrupts, convolution and im2col, KV cache, hardware multi-head, soft abort, outstanding bursts, data widths other than INT8, concurrent SA and VU.

## Appendix A: Worked examples

Unlisted elements are 0. VU latencies are for `PAR = 8`.

| Id | Operation | Inputs | Result | T |
|---|---|---|---|---|
| A.1 | GEMM, ARR=8 | M=K=N=8, A all 1, W all 2, bias 0, mult 1, shift 1, clamp [-128,127] | Y all 8 | 45 |
| A.2 | LINEAR | S=1, kb=1, A row all 1, weight column 0 all 1, `bias[0]=36`, mult 1, shift 1 | `dst[0][0]=50` | 11 |
| A.3 | ATTN, two tiles | S=16, mult 32, shift 0; `Q[i][0]=1`; `K[j][0]`=3 for j<8 else 5; `V[j][0]`=10 for j<8 else 30 | every row `dst[i][0]=26`, `m=160`, `l=327680` | 768 |
| A.4 | ATTN, causal | A.3 with causal=1 | rows 0-15 `dst[i][0]` = 10,10,10,10,10,10,10,10,17,20,22,23,24,25,26,26; row 8 `m=160`, `l=98304` | 736 |
| A.5 | ATTN, fraction | S=2, mult 16, shift 0; `Q[0][0]=Q[1][0]=1`; `K[1][0]=1`; `V[0][0]=100` | `m=16`, `l=55938`, `dst[i][0]=41` | 88 |
| A.6 | LN | lanes 0-31 = 10, lanes 32-63 = -10; gamma 64, bias 0, shift 10 | lanes 0-31 = 64, lanes 32-63 = -64 | `62*S` |
| A.7 | GELU | b=80, k=7092, mult 37, shift 19; x = 32, -32, 0 | 27, -5, 0 | `4*S` |
| A.8 | ADD | mult=mult_b=1, shift 1; (5,2), (-3,-2), (100,100) | 4, -2, 100 | `3*S` |

Command words for A.1 (ARR=8): `CMD0=0x00000003`, `CMD1=0x00080008`, `CMD2=0x00000008`, `CMD3=0x00007F80`.

Command words for the LOAD of section 6.3 into SA_A record 0: `CMD0=0x00000001`, `CMD1=0x00001FFD`, `CMD2=0`, `CMD3=0x00010002`, `CMD4=0`.

## Appendix B: MNIST MLP batch (informative)

M = 64 images, ARR = 8, ReLU by `act_min = 0`, `out_zp = 0`.

| Step | Command | Setting |
|---|---|---|
| 1 | LOAD SA_P | layer 1, 64 records |
| 2 | LOAD SA_W | layer 1, `nrec=8`, `nrow=784`, `int_stride=8` |
| 3 | LOAD SA_A | images, `nrec=98`, `nrow=64`, `int_stride=98`, `ext_stride=784` |
| 4 | FENCE | |
| 5 | GEMM | K=784, N=64 (T = 104105) |
| 6 | FENCE | |
| 7 | STORE SA_Y | `nrec=8`, `nrow=64`, `int_stride=8` |
| 8 | FENCE | |
| 9 | LOAD SA_A | hidden values, `nrec=8`, `nrow=64`, `int_stride=98`, `ext_stride=64` |
| 10 | LOAD SA_P | layer 2 |
| 11 | LOAD SA_W | layer 2, `nrec=8`, `nrow=64`, `int_stride=8` |
| 12 | FENCE | |
| 13 | GEMM | K=64, N=10 (T = 2273) |
| 14 | FENCE | |
| 15 | STORE SA_Y | scores; the host takes the argmax |

## Appendix C: Transformer block (informative)

Pre-norm block with S = 64 on VU. `x` is in slot 0. Weight, parameter and input data are loaded first, followed by a FENCE.

| Step | Command | Source slots | Destination | Weight slots |
|---|---|---|---|---|
| 1 | LN | 0 | 1 | |
| 2-4 | LINEAR (Q, K, V) | 1 | 2, 3, 4 | 0, 1, 2 |
| 5 | ATTN | 2, 3, 4 | 5 | |
| 6 | LINEAR (output projection) | 5 | 6 | 3 |
| 7 | ADD | 0, 6 | 7 | |
| 8 | LN | 7 | 8 | |
| 9-12 | LINEAR (feed-forward 1) | 8 | 9, 10, 11, 12 | 4, 5, 6, 7 |
| 13-16 | GELU | 9 to 12 | in place | |
| 17 | LINEAR, `kb=4` (feed-forward 2) | 9 to 12 | 13 | 8 to 11 |
| 18 | ADD | 7, 13 | 14 | |

With `PAR = 8` and no causal mask, the sum of T over the 18 commands is 22016.

## Appendix D: Requirement groups

| Group | Codes |
|---|---|
| Registers | REG-001 to REG-006 |
| Memories | MEM-001 to MEM-006 |
| Queues | QUE-001 to QUE-008 |
| DMA | DMA-001 to DMA-010 |
| Numerics | NUM-001, 002, 010-014, 020, 021, 030-037, 040, 050-052, 060, 061, 070-072 |
| Timing | TIM-001 to TIM-005, TIM-010 to TIM-014, TIM-020 to TIM-023 |
| Errors | ERR-001 to ERR-007, ERR-010 to ERR-015 |
| Reset | RST-001 to RST-005 |
| Observability | OBS-001 to OBS-007 |
| Constraints | CON-001 to CON-004 |

The parameter, port, register, memory and encoding tables are normative.
