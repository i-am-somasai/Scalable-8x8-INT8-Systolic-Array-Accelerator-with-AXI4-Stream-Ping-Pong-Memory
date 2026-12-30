# Project overview

## What this accelerator is

This repository implements a parameterized, output-stationary **INT8 systolic array matrix-multiplication accelerator** (`C = A x B`) in IEEE 1800-2012 SystemVerilog. It uses signed INT8 operands, signed INT32 internal accumulation, multi-K tiling, dual-bank ping-pong tile buffers, and AXI4-Stream input/output interfaces.

## Why output-stationary

In an output-stationary array, each processing element (PE) keeps its partial sum register stationary across all `K` tiles while `A` streams left-to-right and `B` streams top-to-bottom. That avoids writing partial sums back to external memory during multi-K accumulation and lets completed matrix rows drain vertically through the bottom edge with **no output de-skew buffer**.

## Supported sizes and data formats

- **Array dimensions:** Parameterized square grids (`ARRAY_ROWS == ARRAY_COLS`, checked at elaboration with `$error`). Verified in simulation at `4x4`, `8x8` (default), `16x16`, and `21x21`.
- **Inputs (`s_axis_tdata`):** Signed INT8 (`DATA_WIDTH = 8`), packed `ARRAY_ROWS` elements per beat (`64` bits at 8x8). Matrix `A` must be pre-transposed into columns; matrix `B` streams row-by-row.
- **Accumulators:** Signed INT32 (`ACC_WIDTH = 32`), supporting up to `131,071` consecutive worst-case `(-128) * (-128)` products without overflow.
- **Outputs (`m_axis_tdata`):**
  - Default (`REQUANT_EN = 0`): Raw signed INT32 accumulators (`ARRAY_COLS * ACC_WIDTH` = `256` bits at 8x8).
  - Optional (`REQUANT_EN = 1`): Combinational shift-only round-half-up scaling (`REQUANT_SHIFT`), optional ReLU (`RELU_EN`), and signed saturation to INT8 (`ARRAY_COLS * DATA_WIDTH` = `64` bits at 8x8).

## Simulated vs physically implemented

- **Verified in simulation:** Unit testbenches (`make test`), 1,008-transaction multi-K system testbench (`make sim` and `make sim-requant`), mid-flight synchronous resets, Verilator `-Wall` lint, and Verilator `--assert --coverage` (`scripts/regress.sh`).
- **Physically implemented (8x8 default, `REQUANT_EN = 0`, SKY130A):** Yosys synthesis, OpenROAD placement/CTS/routing/fillers, OpenRCX extraction export, multi-corner GRT-RC STA (`tt`, `ss`, `ff`), Magic GDS stream-out + `drc(full)`, and Netgen LVS. No FPGA flow or tapeout/silicon bring-up exists.

See the [README results table](../README.md#results-at-a-glance) and [ASIC flow report](asic_flow.md) for measured numbers.

## End-to-end design and verification flow

```mermaid
flowchart LR
    A["SystemVerilog RTL"] --> B["Verilator Lint (-Wall)"]
    A --> C["Icarus / Verilator Sim"]
    G["Python Golden Model"] --> C
    A --> D["Yosys Synthesis (SKY130 / Generic)"]
    D --> E["Pre-route STA Diagnostic"]
    D --> F["OpenROAD P&R + Fillers"]
    F --> H["Multi-corner STA (tt / ss / ff)"]
    F --> I["Magic GDS + DRC + Extract"]
    I --> J["Netgen LVS vs route_pwr.v"]
```
