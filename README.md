# Scalable INT8 systolic array accelerator

[![SystemVerilog CI](https://github.com/i-am-somasai/Scalable-8x8-INT8-Systolic-Array-Accelerator-with-AXI4-Stream-Ping-Pong-Memory/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/i-am-somasai/Scalable-8x8-INT8-Systolic-Array-Accelerator-with-AXI4-Stream-Ping-Pong-Memory/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

An output-stationary INT8 matrix-multiplication accelerator in SystemVerilog with signed INT32 accumulation, multi-K tiling, ping-pong tile buffers, and AXI4-Stream interfaces, verified in simulation and routed on SKY130.

## Results at a glance

| Check | Outcome |
|---|---|
| RTL tests (`Icarus Verilog 14.0`, `Verilator 5.055`, `Python 3.14.9`, `numpy 2.5.5`) | 7/7 unit testbenches and 1,008 transactions (2,552 K-tiles) passed with 0 mismatches |
| Assertions and coverage (`Verilator --assert --coverage`) | 7 `assert property` checks active (0 failures), 5/5 `cover property` points hit |
| SKY130 synthesis (`Yosys 0.71+77`, `sky130_fd_sc_hd__tt_025C_1v80`) | 69,793 cells, 592,694.69 um^2 standard-cell area, 0 latches (memories as flip-flops) |
| Post-route timing at 100 MHz (`tt_025C_1v80`, global-route RC) | Setup +0.037 ns, hold +0.103 ns (`-hold_margin 0.10`), 708,856 um^2 (54% util), ~45.6 mW; fails `ss` setup (-8.934 ns) & `ff` hold (-0.153 ns) — see [docs/asic_flow.md](docs/asic_flow.md) |
| DRC and LVS (`OpenROAD v2.0-17598`, `Magic 8.3.722`, `Netgen 1.5.337`) | OpenROAD DRC: 0; Magic DRC: 1,041 (`0` N-well/HVI/tap, `1,040` `met3.6`, `1` `met2.1`); Netgen LVS: **Circuits match uniquely** (`0` top-level disconnected pins) |

Results above were measured locally with the tool versions listed. CI runs `make lint`, `make test`, `make sim`, `make sim-requant` (`RELU_EN=0` and `1`), and `make synth` using Ubuntu's apt-packaged tool versions. See [docs/asic_flow.md](docs/asic_flow.md) for the three-corner table and signoff summaries.

## Architecture

```text
                       +------------------------+
s_axis (64-bit) ------>|   axi_stream_input     |
(A^T then B tiles)     | (FSM, no skid buffer)  |
                       +-----------+------------+
                                   | wr_en_a/b, wr_addr_a/b, load_done/is_last
                                   v
+----------------------+   +-------+------------+   +------------------------+
| accelerator_         |<->| buffer_controller  |<->| ping_pong_buffer (A/B) |
| controller (FSM)     |   | (load/compute ptr) |   | (2 dual-bank memories) |
+----------+-----------+   +--------------------+   +-----------+------------+
           | array_en/clear/drain                               | rd_data_a/b
           |                                                    v
           |               +------------------------------------+----+
           |               |   array_feeder (A and B triangular skew)|
           |               +--------------------+--------------------+
           |                                    | skewed_a_flat, skewed_b_flat
           |                                    v
           |               +--------------------+--------------------+
           |               |  systolic_array (NxN output-stationary) |
           |               |  INT8 x INT8 -> INT32 acc (row drain)   |
           |               +--------------------+--------------------+
           |                                    | flat_acc_out (256-bit)
           v                                    v
           +-------------->|  axi_stream_output (2-entry skid buf)  |---> m_axis (256-bit)
                           +----------------------------------------+
```

| Module | Role |
|---|---|
| `systolic_accelerator_top` | Structural top wrapper, square parameter check, `rd_phase` alignment |
| `axi_stream_input` | AXI4-Stream slave receiver for A^T then B tiles, no skid buffer |
| `output_requant` | Optional post-drain shift/round/ReLU/saturate stage (off by default) |
| `axi_stream_output` | AXI4-Stream master transmitter with 2-entry output skid buffer |
| `buffer_controller` | Decoupled `load_ptr` and `compute_ptr` bank valid/last handshake |
| `ping_pong_buffer` | Dual-bank synchronous memory for tile overlap |
| `accelerator_controller` | Control FSM (`IDLE`, `INIT`, `COMPUTE`, `DRAIN`) and clear/drain sequencing |
| `array_feeder` | Triangular shift registers delaying lane `i` by `i` cycles |
| `systolic_array` | Parameterized NxN mesh connecting PE boundaries |
| `systolic_array_2x2` | Fixed 2x2 bring-up variant used by unit tests |
| `systolic_pe` | Leaf signed INT8 multiplier and 32-bit accumulator with drain shift |

## Key features

- Parameterized square PE arrays (`ARRAY_ROWS == ARRAY_COLS`, checked at elaboration via `$error`) with automatic AXI width derivation.
- Output-stationary dataflow keeping partial sums stationary inside PEs and draining rows vertically without an output de-skew network.
- Multi-K tiling controlled by `s_axis_tlast` on the final beat of matrix B before draining raw INT32 results.
- Dual-bank ping-pong buffers allowing tile `k+1` to stream in over `s_axis` while tile `k` executes.
- Output 2-entry skid buffer handling arbitrary `m_axis_tready` backpressure; `axi_stream_input` uses registered FSM handshaking.
- Golden reference in `python/generate_vectors.py` using NumPy when installed and an automatic pure-Python fallback.

## Quick start

Requirements: `iverilog` and `python3` for unit tests and system simulation, `verilator` for `make lint` and `scripts/regress.sh`, and optionally `yosys` and `numpy` (`pip install -r requirements.txt`).

```bash
git clone https://github.com/i-am-somasai/Scalable-8x8-INT8-Systolic-Array-Accelerator-with-AXI4-Stream-Ping-Pong-Memory.git
cd Scalable-8x8-INT8-Systolic-Array-Accelerator-with-AXI4-Stream-Ping-Pong-Memory

make lint              # Verilator -Wall across all RTL
make test              # Run unit testbenches
make sim               # Generate vectors, simulate top RTL, compare INT32 outputs
bash scripts/regress.sh  # Run Icarus Verilog and Verilator (--assert --coverage)
```

## ASIC flow

Synthesis, timing analysis, and OpenROAD P&R resolve SKY130A from `$PDK_ROOT`, `~/.volare`, `~/.ciel`, or `/usr/share/pdk/sky130A` (when absent, `make synth` runs generic Yosys synthesis). OpenROAD `v2.0-17598` (`openroad_2.0-17598-ga008522d8_amd64-ubuntu-22.04.deb`) provides `openroad` and `sta`. On my machine `~/tools/environment` is a small script that adds the extracted OpenROAD binaries to `PATH`; it is not part of the repository, so replace that line with your OpenROAD install path.

```bash
source ~/tools/environment
make synth                                              # ~2 s -> synth_netlist.v
sta synth/sta.tcl                                       # <1 s diagnostic on unbuffered netlist
openroad -threads 4 -no_splash -exit synth/openroad_flow.tcl  # ~49 min -> openroad/ and reports/
```

See [docs/build_and_run.md](docs/build_and_run.md) and [docs/asic_flow.md](docs/asic_flow.md) for details and report references.

## What was run and what was not

| Check | Status | Scope and notes |
|---|---|---|
| `make sim` (pure Python and NumPy) | PASS | Full RTL simulation with randomized stalls and mid-`LOAD_A`/`COMPUTE`/`DRAIN` resets |
| `scripts/regress.sh` (Verilator coverage) | PASS | Same system stimulus under Verilator `--assert --coverage` |
| `make test` and `make lint` | PASS | Unit testbench suite passes; 0 lint warnings under Verilator `-Wall` |
| Parameter scaling sweep | PASS | Verified at 4x4, 8x8, 16x16, and 21x21; 4x8 fails elaboration as intended |
| `make synth` (Yosys + SKY130) | PASS | Standard-cell netlist in `reports/synth_stats.txt` (both PDK and generic paths work) |
| `sta synth/sta.tcl` | DIAGNOSTIC ONLY | Pre-route unbuffered check: `-321.16 ns` WNS from `acc_ctrl_inst/_092_/Y` (`array_drain`) and `axi_out_inst/_2324_/Y` (`_0518_`) in [reports/sta_setup.rpt](reports/sta_setup.rpt) |
| `openroad -threads 4 -no_splash -exit synth/openroad_flow.tcl` | PASS | Placement, CTS, routing (`-clean_patches`), fillers (`114,886`), powered netlist, and OpenRCX SPEF export (`tt_025C_1v80` timing uses global-route RC estimates; see [docs/asic_flow.md](docs/asic_flow.md)) |
| `openroad -no_splash -exit synth/sta_corners.tcl` | FAILS `ss`/`ff` | Reproduces `tt` exactly (`+0.037` / `+0.103 ns`); `ss` setup `-8.934 ns` (`Fmax ≈ 52.82 MHz`), `ss` hold `-0.371 ns`, `ff` hold `-0.153 ns` (nominal global-route RC) |
| `bash synth/gds_lvs.sh` (Magic `8.3.722`, Netgen `1.5.337`) | LVS PASS / DRC FINDINGS | `146 MB` GDS (untracked); Netgen LVS **`Circuits match uniquely.`** (`0` top-level disconnected pins); Magic DRC `COUNT=1,041` (`1,040` `met3.6`, `1` `met2.1`, `0` N-well/HVI/tap) |
| FPGA synthesis and board bring-up | NOT PRESENT | No `.xdc` file or Vivado flow in this repository |

## Limitations and future work

- `axi_stream_input` has no input skid buffer, unlike `axi_stream_output`.
- Output words leave as raw INT32 sums by default; optional hardware shift/round/saturation/ReLU (`output_requant`, `REQUANT_EN=1`) is available at elaboration time (shift-only, no runtime control registers).
- Only square arrays are supported (`ARRAY_ROWS == ARRAY_COLS`).
- Multi-corner RC closure (`ss` setup `-8.934 ns`, `ss` hold `-0.371 ns`, `ff` hold `-0.153 ns` at nominal global-route RC), the remaining `1,041` Magic DRC entries (`1,040` `met3.6`, `1` `met2.1`), IR drop, and FPGA flow files remain open. (SRAM macro replacement for `ping_pong_buffer` was evaluated and **not** recommended at 8x8; see [docs/sram_feasibility.md](docs/sram_feasibility.md).)

## Repository structure

```text
.
├── .github/workflows/ci.yml
├── .gitignore
├── CHANGELOG.md
├── LICENSE
├── Makefile
├── README.md
├── requirements.txt
├── docs/                          # README, architecture, asic_flow, axi4_stream, build_and_run,
│                                  # known_issues_and_lessons, limitations_and_future_work,
│                                  # module_documentation, overview, ping_pong_buffer,
│                                  # replication_guide, sram_feasibility, systolic_dataflow,
│                                  # troubleshooting, verification
├── openroad/.gitkeep
├── python/                        # compare_results.py, generate_vectors.py, golden_model.py
├── reports/                       # magic_drc_summary.txt, netgen_lvs_summary.txt,
│                                  # openroad_{drc,hold,power,setup,whs,wns}.rpt,
│                                  # openroad_utilization.txt, sta_setup.rpt, synth_stats.txt
├── rtl/
│   ├── array/                     # systolic_array.sv, systolic_array_2x2.sv
│   ├── axi/                       # axi_stream_input.sv, axi_stream_output.sv, output_requant.sv
│   ├── control/                   # accelerator_controller.sv, array_feeder.sv
│   ├── memory/                    # buffer_controller.sv, ping_pong_buffer.sv
│   ├── pe/                        # systolic_pe.sv
│   └── top/                       # systolic_accelerator_top.sv
├── scripts/regress.sh
├── synth/                         # constraints.sdc, gds_lvs.sh, magic_gds_drc_ext.tcl,
│                                  # netgen_lvs.tcl, openroad_flow.tcl, sta.tcl,
│                                  # sta_corners.tcl, synth.tcl
├── tb/                            # accelerator_tb, array_feeder_tb, axi_stream_tb,
│                                  # output_requant_tb, pe_tb, ping_pong_tb,
│                                  # systolic_array_2x2_tb, systolic_array_tb
└── verification/golden_vectors/   # A.hex, B.hex, C_exp.hex, K_tiles.hex
```

## Documentation index

- [docs/README.md](docs/README.md) - Documentation index
- [docs/overview.md](docs/overview.md) - Project overview and end-to-end flow diagram
- [docs/replication_guide.md](docs/replication_guide.md) - Fresh-machine step-by-step reproduction guide
- [docs/architecture.md](docs/architecture.md) - Block diagram, hierarchy, and design choices
- [docs/systolic_dataflow.md](docs/systolic_dataflow.md) - Output-stationary dataflow, worked 2x2 example, and multi-K tiling
- [docs/ping_pong_buffer.md](docs/ping_pong_buffer.md) - Dual-bank memory pointers and overlap
- [docs/axi4_stream.md](docs/axi4_stream.md) - AXI4-Stream packing, sequence diagram, `TLAST` framing, and skid buffer
- [docs/module_documentation.md](docs/module_documentation.md) - Top-level port/parameter tables, FSM diagrams, and module reference
- [docs/verification.md](docs/verification.md) - Golden model, unit/system testbenches, assertions, and cover properties
- [docs/build_and_run.md](docs/build_and_run.md) - Toolchain, simulation targets, and ASIC scripts
- [docs/asic_flow.md](docs/asic_flow.md) - SKY130 synthesis, OpenROAD P&R, multi-corner STA, Magic DRC, and Netgen LVS
- [docs/sram_feasibility.md](docs/sram_feasibility.md) - SKY130 SRAM macro feasibility study for `ping_pong_buffer`
- [docs/limitations_and_future_work.md](docs/limitations_and_future_work.md) - Hardware limits and open checks
- [docs/known_issues_and_lessons.md](docs/known_issues_and_lessons.md) - Issue history, root causes, and lessons learned
- [docs/troubleshooting.md](docs/troubleshooting.md) - Common tool, environment, and flow issues
- [CHANGELOG.md](CHANGELOG.md) - Release history (`v1.0` through `Unreleased`)

## License

This project is released under the [MIT License](LICENSE).
