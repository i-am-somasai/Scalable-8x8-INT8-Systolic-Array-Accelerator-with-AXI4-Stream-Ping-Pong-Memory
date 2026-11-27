# Scalable 8x8 INT8 Systolic Array Accelerator

An open-source, parameterized, **output-stationary** matrix-multiplication accelerator written in SystemVerilog, featuring signed INT8 MACs, INT32 accumulators, arbitrary multi-K tiling, ping-pong double buffering, and AXI4-Stream interfaces.

---

## Architecture Overview

```text
                       +------------------------+
s_axis (64-bit) ------>|   axi_stream_input     |
(A^T then B tiles)     | (FSM, no skid buffer)  |
                       +-----------+------------+
                                   | wr_en_a/b, wr_addr, load_done/is_last
                                   v
+----------------------+   +-------+------------+   +------------------------+
| accelerator_         |<->| buffer_controller  |<->| ping_pong_buffer (A/B) |
| controller (FSM)     |   | (load/compute ptr) |   | (2x dual-bank SRAM)    |
+----------+-----------+   +--------------------+   +-----------+------------+
           | array_en/clear/drain                               | rd_data_a/b
           |                                                    v
           |               +------------------------------------+----+
           |               |   array_feeder (A & B triangular skew)  |
           |               +--------------------+--------------------+
           |                                    | skewed_a_flat, skewed_b_flat
           |                                    v
           |               +--------------------+--------------------+
           |               |  systolic_array (NxN Output-Stationary) |
           |               |  INT8 x INT8 -> INT32 acc (row drain)   |
           |               +--------------------+--------------------+
           |                                    | flat_acc_out (256-bit)
           v                                    v
           +-------------->|  axi_stream_output (2-entry Skid Buf)  |---> m_axis (256-bit)
                           +----------------------------------------+
```

### Implemented Features
- **Parameterized Square Systolic Array:** `ARRAY_ROWS == ARRAY_COLS` (`8x8` default; verified at `4x4`, `8x8`, `16x16`, and `21x21`; elaboration-time `$error` if `ARRAY_ROWS != ARRAY_COLS`). `AXIS_DATA_WIDTH` and `M_AXIS_WIDTH` derive automatically from array dimensions and data widths.
- **Signed INT8 MACs & INT32 Accumulators:** Output-stationary PEs accumulate `INT8 x INT8` products in signed 32-bit registers and stream raw INT32 outputs row-by-row during `DRAIN` (no post-MAC quantization/ReLU).
- **Multi-K Matrix Tiling:** `s_axis_tlast` on the final beat of Matrix B marks the final K-tile (`load_is_last`), allowing arbitrary K-tile accumulation before draining.
- **Ping-Pong Double Buffering:** Decoupled `load_ptr` and `compute_ptr` in `buffer_controller` allow simultaneous loading of tile `k+1` while computing tile `k`.
- **AXI4-Stream I/O (Output Skid Buffer):** `axi_stream_output` implements a 2-entry skid buffer (`data_reg` + `skid_data_reg`) for zero-bubble `m_axis_tready` backpressure. `axi_stream_input` uses registered FSM handshaking (`s_axis_tready`) without an input skid buffer.
- **Golden Model (NumPy + Pure-Python Fallback):** `python/generate_vectors.py` uses NumPy when installed and falls back automatically to pure Python, generating **1,008** transactions (`8` directed corner/boundary cases + `1,000` randomized multi-K transactions with `K` in `1..4`, totaling `2,552` K-tiles).

---

## Quick Start

Ensure you have `iverilog`, `python3`, and optionally `verilator`, `yosys`, and `numpy` (`pip install -r requirements.txt`) installed:

```bash
git clone https://github.com/i-am-somasai/Scalable-8x8-INT8-Systolic-Array-Accelerator-with-AXI4-Stream-Ping-Pong-Memory.git
cd Scalable-8x8-INT8-Systolic-Array-Accelerator-with-AXI4-Stream-Ping-Pong-Memory

make lint   # Verilator -Wall strict lint check
make test   # Run all 5 unit testbenches (PE, 2x2, 8x8 array, ping-pong, AXI-Stream)
make sim    # Generate 1,008 multi-K vectors, simulate top RTL, compare INT32 outputs
```

To run the full Icarus Verilog + Verilator (`--assert --coverage`) regression suite:
```bash
bash scripts/regress.sh
```
*(Pass `+DUMP_VCD` to `vvp` if you want to generate `accelerator.vcd` for GTKWave.)*

---

## Repository Structure

```text
.
├── Makefile                      # Unified targets: sim, test, lint, synth, clean
├── requirements.txt              # Optional Python dependencies (numpy)
├── config.json                   # OpenLane configuration reference
├── rtl/
│   ├── pe/systolic_pe.sv         # Signed INT8 MAC + INT32 accumulator PE
│   ├── array/                    # Parameterized systolic_array.sv + 2x2 bring-up variant
│   ├── memory/                   # ping_pong_buffer.sv & buffer_controller.sv
│   ├── control/                  # array_feeder.sv (skew) & accelerator_controller.sv (FSM)
│   ├── axi/                      # axi_stream_input.sv & axi_stream_output.sv (skid buffer)
│   └── top/systolic_accelerator_top.sv
├── tb/
│   ├── pe_tb.sv                  # Unit TB: PE signed math, clear, stall, drain
│   ├── systolic_array_2x2_tb.sv  # Unit TB: 2x2 manual wavefront & drain
│   ├── systolic_array_tb.sv      # Unit TB: 8x8 parameterized array
│   ├── ping_pong_tb.sv           # Unit TB: double-buffer overlap & is_last swap
│   ├── axi_stream_tb.sv          # Unit TB: AXI input load & output skid buffer
│   └── accelerator_tb.sv         # System TB: mid-LOAD/COMPUTE/DRAIN resets + 1008 multi-K tx
├── python/
│   ├── golden_model.py           # INT8->INT32 matmul reference (NumPy + pure Python)
│   ├── generate_vectors.py       # Generates 1,008 multi-K hex vector sets
│   └── compare_results.py        # Byte-for-byte C_exp.hex vs C_rtl.hex comparator
├── verification/
│   └── golden_vectors/           # Committed 8-tx reference hex vectors
├── synth/
│   ├── constraints.sdc           # 100 MHz (10 ns) SDC constraints
│   ├── synth.tcl                 # Yosys SKY130 synthesis (resolves $PDK_ROOT / ~/.volare)
│   ├── sta.tcl                   # OpenSTA timing script (unexecuted)
│   └── openroad_flow.tcl         # OpenROAD P&R template (unexecuted)
├── scripts/
│   ├── regress.sh                # Icarus + Verilator (--assert --coverage) regression
│   ├── extract_ppa.py            # PPA report parser
│   └── debug/                    # Archived bring-up & VCD inspection scripts
├── docs/                         # Detailed architecture, verification, and ASIC docs
├── reports/                      # Placeholder directory for STA/OpenROAD reports
└── openroad/                     # Placeholder directory for P&R DEF/Verilog outputs
```

---

## Measured Verification & Synthesis Results

| Check / Flow | Tool | Result | Notes |
|---|---|---|---|
| System Simulation (`make sim`) | Icarus Verilog `14.0` + `compare_results.py` | **PASS** | `1,008` transactions (`2,552` K-tiles, `K` in `1..4`), mid-`LOAD_A`/`COMPUTE`/`DRAIN` resets, random AXI stalls, `0` mismatches |
| System Simulation (`regress.sh`) | Verilator `5.055` (`--assert --coverage`) | **PASS** | `1,008` transactions, `0` mismatches, `7` SVAs active (`0` failures), `5/5` `cover property` points hit |
| Unit Testbenches (`make test`) | Icarus Verilog `14.0` | **PASS** | `5/5` unit TBs pass (`pe_tb`, `systolic_array_2x2_tb`, `systolic_array_tb`, `ping_pong_tb`, `axi_stream_tb`) |
| Strict Lint (`make lint`) | Verilator `5.055` (`-Wall`) | **PASS** | `0` warnings across all RTL (`-Wall`, no `-Wno-*` flags) |
| Parameter Scaling (`4x4`, `8x8`, `16x16`, `21x21`) | Icarus Verilog `14.0` | **PASS** | All 4 square sizes pass by overriding only `ARRAY_ROWS`/`ARRAY_COLS`; `4x8` cleanly errors at elaboration |
| ASIC Synthesis (`make synth`) | Yosys `0.71+77` (`sky130_fd_sc_hd__tt_025C_1v80`) | **PASS** | `69,793` standard cells, `592,694.69 um^2` chip area (`24.52%` sequential), `0` inferred latches; SRAMs mapped to FFs |
| Static Timing Analysis (`synth/sta.tcl`) | OpenSTA | **NOT RUN** | `sta` binary not installed in audit environment (`reports/` empty) |
| Place & Route (`synth/openroad_flow.tcl`) | OpenROAD | **NOT RUN** | `openroad` binary not installed in audit environment (`openroad/` empty) |
| FPGA Bring-up | Vivado / `.xdc` | **NOT PRESENT** | Project targets RTL verification & SKY130 ASIC flow only |

---

## Assertions, Coverage & Known Limitations

- **SVA & Coverage:** `7` `assert property` assertions (`axi_stream_input.sv`, `axi_stream_output.sv`, `accelerator_controller.sv`, `systolic_accelerator_top.sv`) and `5` `cover property` checks (`tb/accelerator_tb.sv`) are wrapped in `` `ifndef __ICARUS__ `` and execute under Verilator `--assert --coverage` or commercial SV simulators.
- **Output-Stationary Only:** CNN workloads require software `im2col` lowering. Outputs are raw signed 32-bit integers (`256` bits per 8-element row); quantization/ReLU is left to downstream software or DMA post-processing.
- **Accumulator Range:** Accumulating more than `131,071` consecutive MACs of worst-case `(-128)*(-128)` will overflow signed INT32.

See [docs/README.md](docs/README.md) for detailed design and flow documentation.
