# Documentation index

Technical documentation for the parameterized INT8 output-stationary systolic array accelerator.

## Overview and getting started

- [Project overview](overview.md) - Purpose, output-stationary choice, supported formats, and end-to-end flow diagram
- [Replication guide](replication_guide.md) - Fresh-machine setup, exact commands, runtimes, and expected outputs
- [Build and run](build_and_run.md) - Tool requirements, simulation targets, and ASIC scripts
- [Troubleshooting](troubleshooting.md) - Common tool, environment, and flow issues with fixes

## Architecture and datapath

- [Hardware architecture](architecture.md) - Top-level block diagram, module hierarchy, datapath diagram, and design trade-offs
- [Systolic dataflow](systolic_dataflow.md) - Output-stationary MAC array, worked 2x2 example, input skew, drain shifting, and multi-K tiling
- [Ping-pong buffering](ping_pong_buffer.md) - Dual-bank tile storage, pointer ownership, and load/compute overlap
- [AXI4-Stream interface](axi4_stream.md) - Transaction sequence, byte packing, `TLAST` framing, and 2-entry output skid buffer
- [Module documentation](module_documentation.md) - Top-level port/parameter tables, FSM diagrams, module reference, and RTL conventions

## Verification

- [Verification](verification.md) - Golden reference model, 1,008-transaction multi-K test suite, unit testbenches, assertions, and cover properties

## Physical design, studies, and history

- [ASIC synthesis and physical design](asic_flow.md) - SKY130 Yosys synthesis, OpenROAD P&R, multi-corner STA table, Magic DRC, and Netgen LVS
- [SRAM macro feasibility study](sram_feasibility.md) - Area, port, timing, and flow evaluation of SKY130 SRAM macros for `ping_pong_buffer`
- [Limitations and future work](limitations_and_future_work.md) - Known hardware limits, open checks, and future extensions
- [Known issues and lessons](known_issues_and_lessons.md) - Project issue history, root causes, statuses, and lessons learned
