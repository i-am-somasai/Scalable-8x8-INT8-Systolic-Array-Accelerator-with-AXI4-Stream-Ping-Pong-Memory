# Build, simulation, and ASIC tools

## Toolchain requirements

| Tool | Purpose | Needed for |
|---|---|---|
| `iverilog` / `vvp` | SystemVerilog simulation | `make test`, `make sim`, `regress.sh` |
| `python3` | Vector generation and comparison (`numpy` optional via `requirements.txt`) | `make sim`, `regress.sh` |
| `verilator` | `-Wall` lint and `--assert --coverage` regression | `make lint`, `regress.sh` |
| `make` | Build target orchestration | All `Makefile` targets |
| `yosys` | RTL synthesis (`sky130_fd_sc_hd` when PDK is present, generic otherwise) | `make synth` |
| `openroad`, `sta` | Pre-route STA diagnostic and SKY130 P&R + OpenRCX | `synth/sta.tcl`, `synth/openroad_flow.tcl` |
| SKY130A PDK | `sky130_fd_sc_hd` `.lib`/`.lef`/`.tlef` and OpenRCX magic rules | SKY130 synthesis, STA, P&R |
| `gtkwave` | Optional VCD waveform inspection | Viewing `accelerator.vcd` |

## Clone and run RTL checks

```bash
git clone https://github.com/i-am-somasai/Scalable-8x8-INT8-Systolic-Array-Accelerator-with-AXI4-Stream-Ping-Pong-Memory.git
cd Scalable-8x8-INT8-Systolic-Array-Accelerator-with-AXI4-Stream-Ping-Pong-Memory

# If using OSS CAD Suite for iverilog, verilator, and yosys:
source ~/oss-cad-suite/environment

make lint   # Verilator --lint-only -Wall across all RTL (0 -Wno-* overrides)
make test   # Compile and run all 7 unit testbenches with Icarus Verilog
make sim    # Generate 1,008 multi-K vectors, simulate top RTL, compare INT32 outputs
make sim-requant REQUANT_SHIFT=8 RELU_EN=0  # Same run with output_requant enabled (INT8 output)
make sim-requant REQUANT_SHIFT=8 RELU_EN=1  # Same run with output_requant + ReLU enabled
```

To run both Icarus Verilog and Verilator (`--assert --coverage`) end to end:

```bash
bash scripts/regress.sh
```

To dump `accelerator.vcd` for waveform debugging:

```bash
vvp sim.vvp +DUMP_VCD
gtkwave accelerator.vcd &
```

## Run synthesis, STA, and P&R

Synthesis, STA, and P&R scripts resolve the SKY130A PDK from `$PDK_ROOT`, `~/.volare/volare/sky130/versions/*/sky130A`, `~/.ciel/ciel/sky130/versions/*/sky130A`, or `/usr/share/pdk/sky130A`. If no PDK is present, `make synth` falls back to generic technology-independent Yosys synthesis.

OpenROAD `v2.0-17598` (`openroad_2.0-17598-ga008522d8_amd64-ubuntu-22.04.deb` from Precision Innovations' `2024-12-14` release) provides both `openroad` and `sta`. On my machine `~/tools/environment` is a small script that adds the extracted OpenROAD binaries (`openroad` and `sta`) to `PATH`; it is not part of the repository. Replace that line with your OpenROAD installation path:

```bash
source ~/tools/environment

make synth                                              # ~2 s -> synth_netlist.v
sta synth/sta.tcl                                       # <1 s pre-route unbuffered diagnostic
openroad -threads 4 -no_splash -exit synth/openroad_flow.tcl  # ~49 min -> openroad/ and reports/
```
