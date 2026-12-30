# Documentation index

Technical documentation for the parameterized INT8 output-stationary systolic array accelerator.

## Architecture and datapath

- [Hardware architecture](architecture.md) - Top-level block diagram, module hierarchy, and architectural trade-offs
- [Systolic dataflow](systolic_dataflow.md) - Output-stationary MAC array, input skew, drain shifting, and multi-K tiling
- [Ping-pong buffering](ping_pong_buffer.md) - Dual-bank tile storage, pointer ownership, and load/compute overlap
- [AXI4-Stream interface](axi4_stream.md) - Input FSM handshaking, byte packing, `TLAST` framing, and 2-entry output skid buffer
- [Module documentation](module_documentation.md) - Module-by-module parameters, ports, FSM states, and RTL conventions

## Verification and build

- [Verification](verification.md) - Golden reference model, 1,008-transaction multi-K test suite, unit testbenches, assertions, and cover properties
- [Build and run](build_and_run.md) - Tool requirements, simulation targets, and scripts for synthesis, STA, and P&R

## Physical design and limits

- [ASIC synthesis and physical design](asic_flow.md) - SKY130 Yosys synthesis, pre-route diagnostic STA, OpenROAD P&R, OpenRCX extraction, and report index
- [SRAM macro feasibility study](sram_feasibility.md) - Area, port, timing, and flow evaluation of SKY130 SRAM macros for `ping_pong_buffer`
- [Limitations and future work](limitations_and_future_work.md) - Known hardware limits, missing checks, and future extensions
