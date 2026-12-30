# Limitations and future work

## Current design boundaries

- No input skid buffer: `axi_stream_output` has a 2-entry skid buffer for downstream `m_axis_tready` backpressure, while `axi_stream_input` applies `s_axis_tready` backpressure directly from its registered FSM with no input skid buffer.
- Square arrays only: Top-level parameters allow `ARRAY_ROWS` and `ARRAY_COLS` scaling, verified at `4x4`, `8x8`, `16x16`, and `21x21`, but non-square arrays (`ARRAY_ROWS != ARRAY_COLS`) trigger an elaboration `$error`.
- Optional output requantization (off by default): By default (`REQUANT_EN = 0`), outputs leave as raw 32-bit signed accumulators (256 bits per row). Setting `REQUANT_EN = 1` enables the combinational `output_requant` stage (arithmetic right shift by `REQUANT_SHIFT` with round-to-nearest half-up, optional `RELU_EN`, and saturation to `[-128, 127]`, shrinking `M_AXIS_WIDTH` to 64 bits). Scaling is shift-only and elaboration-time parameterized; there is no runtime multiplier or control register interface.
- Accumulator range: With signed INT8 operands (max product `(-128)*(-128) = 16,384`), signed 32-bit accumulation holds up to `131,071` consecutive worst-case products before wrapping.
- Dataflow mapping: Output-stationary matrix multiplication fits dense GEMM directly; 2D convolutions require software `im2col` lowering, and matrix `A` must be pre-transposed into columns before streaming.
- Flip-flop memories in synthesis: `ping_pong_buffer` infers flip-flop arrays in SKY130 Yosys synthesis rather than instantiating compiled SRAM macros. See [docs/sram_feasibility.md](sram_feasibility.md) for the measured area and capacity trade-off.

## Verification and physical flow limits

- Simulation tools: Icarus Verilog ignores SystemVerilog `assert property` and `cover property` blocks, so those checks are guarded by `` `ifndef __ICARUS__ `` and execute under `verilator --assert --coverage`.
- Corner coverage: OpenROAD P&R and OpenRCX post-route timing and power estimates cover the typical corner only (`sky130_fd_sc_hd__tt_025C_1v80`). Slow/fast (`ss`/`ff`) corner timing, Magic GDS/DRC, and Netgen LVS were not run.
- No FPGA flow: No `.xdc` constraint file or Vivado project is included.

## Possible next steps

1. Revisit SKY130 SRAM macros (`sky130_sram_*`) only if buffer depth scales well past 8x8 (`DEPTH >= 128`); at 8x8 the [feasibility study](sram_feasibility.md) recommends **not** replacing the flip-flop buffers.
2. Extend `output_requant.sv` with a multiplier or runtime-configurable shift/ReLU interface if per-channel scaling is needed.
3. Run multi-corner STA (`ss`/`ff`), GDS stream-out, Magic DRC, and Netgen LVS.
4. Generalize `accelerator_controller` and `axi_stream_input` to allow `ARRAY_ROWS != ARRAY_COLS`.
