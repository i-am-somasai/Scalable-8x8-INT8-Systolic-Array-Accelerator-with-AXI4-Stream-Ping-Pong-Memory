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
- Corner and signoff coverage: Stage 8 OpenROAD timing uses nominal **global-route RC estimates** (not `route.spef`). At `tt_025C_1v80` (`100 MHz`), setup is `+0.037 ns` and hold is `+0.103 ns`; multi-corner checks (`synth/sta_corners.tcl`) fail `ss_100C_1v60` setup (`-8.934 ns`, `Fmax ≈ 52.82 MHz`), `ss` hold (`-0.371 ns`), and `ff_n40C_1v95` hold (`-0.153 ns`). Netgen LVS passes (`Circuits match uniquely.`, `0` top-level disconnected pins), and Magic DRC dropped from `99,497` to `1,041` entries (`1,040` `met3.6`, `1` `met2.1`, `0` N-well/HVI/tap). See [docs/asic_flow.md](asic_flow.md).
- No FPGA flow: No `.xdc` constraint file or Vivado project is included.

## Possible next steps

1. Revisit SKY130 SRAM macros (`sky130_sram_*`) only if buffer depth scales well past 8x8 (`DEPTH >= 128`); at 8x8 the [feasibility study](sram_feasibility.md) recommends **not** replacing the flip-flop buffers.
2. Extend `output_requant.sv` with a multiplier or runtime-configurable shift/ReLU interface if per-channel scaling is needed.
3. Close `ss`/`ff` multi-corner timing (or lower target frequency from `100 MHz` toward `~52.8 MHz`), perform true multi-corner RC signoff, and clear the remaining `1,040` `met3.6` + `1` `met2.1` Magic DRC entries.
4. Generalize `accelerator_controller` and `axi_stream_input` to allow `ARRAY_ROWS != ARRAY_COLS`.
