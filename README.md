# mini-npu

A small neural processing unit in SystemVerilog, with its specification and
verification environment. RTL and simulation only.

## Features

- AXI4-Lite command port with a DMA queue and a compute queue, ordered by `FENCE`.
- 2D DMA with stride and byte-aligned addresses over a 64-bit AXI4 master.
- INT8 systolic array for matrix multiplication (GEMM).
- INT8 vector unit for one transformer block: LINEAR, ATTN, ADD, LN and GELU.
- Exact compute latency for every command.

## Configurations

| Name | `ARR` (array size) | `PAR` (vector parallelism) |
|---|---:|---:|
| `arr8` | 8 | 8 |
| `arr16` | 16 | 16 |

## RTL modules

The top module is `npu_top`.

| Modules | Content |
|---|---|
| `npu_*` | Registers, command check, queues, scheduler, DMA engine |
| `sa_*` | Systolic array core and its memories |
| `vu_*` | Vector unit, adapted from flash-attention-engine at `360aba1` |

## Verification

A Python golden model, a SystemVerilog testbench with an AXI memory model and
port-only assertions. Sign-off of RTL revision `2c29b41`: 246 of 246 simulation
runs pass in both configurations, all 3554 mandatory coverage bins are hit and no
bug is recorded. The verification plan and the sign-off summary are part of the
repository.

## Running the checks

Tools: Verilator 5.054, Questa Altera Starter FSE 2025.2, GNU Make, and Python
with pytest and NumPy.

```sh
make -C rtl lint      # Verilator lint, both configurations
make -C rtl questa    # Questa compile
make -C dv golden     # golden model tests
make -C dv ci         # full regression and sign-off report
```

On Windows, run them from an MSYS2 UCRT64 shell. The full regression downloads
MNIST on its first run.
