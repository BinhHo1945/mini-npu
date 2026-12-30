# mini-npu

SystemVerilog RTL of a small neural processing unit, specified in `docs/SPEC.md`:
AXI4-Lite command port, DMA and compute queues, AXI4 DMA engine, INT8 systolic
array (GEMM) and INT8 vector unit (LINEAR, ATTN, ADD, LN, GELU).

## RTL

| Files | Content |
|---|---|
| `rtl/npu_top.sv` | Top level; parameters `ARR` (8, 16) and `PAR` (8, 16) |
| `rtl/npu_*.sv` | Registers, command check, queues, DMA engine |
| `rtl/sa_*.sv` | Systolic array core and its memories |
| `rtl/vu_*.sv` | Vector unit, adapted from [flash-attention-engine](https://github.com/BinhHo1945/flash-attention-engine) at `360aba1` |
| `rtl/rtl.f` | Source list in compile order, relative to the repository root |

## Checks

Tools: Verilator 5.054, Questa Altera Starter FSE 2025.2, GNU Make.

```sh
make -C rtl lint      # verilator --lint-only -Wall, both configurations
make -C rtl questa    # compile with vlog, library under sim_out/
```

On Windows run Verilator from an MSYS2 UCRT64 shell, so that the tools are on the
path and have a writable temporary directory.
