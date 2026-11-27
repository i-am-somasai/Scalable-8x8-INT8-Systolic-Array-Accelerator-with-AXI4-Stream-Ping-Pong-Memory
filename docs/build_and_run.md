# How to Build and Run

## 1. Prerequisites

- **Simulation & Synthesis:** Icarus Verilog (`iverilog` / `vvp`), Verilator (`verilator`), Yosys (`yosys`). If using OSS CAD Suite, run `source ~/oss-cad-suite/environment`.
- **Python:** `python3` (standard library fallback works out of the box; optionally install NumPy via `pip install -r requirements.txt` for faster vector generation).
- **SKY130 PDK (for synthesis/STA/P&R):** Installed via Volare (`~/.volare`) or pointed to via `$PDK_ROOT`.

## 2. Clone the Repository

```bash
git clone https://github.com/i-am-somasai/Scalable-8x8-INT8-Systolic-Array-Accelerator-with-AXI4-Stream-Ping-Pong-Memory.git
cd Scalable-8x8-INT8-Systolic-Array-Accelerator-with-AXI4-Stream-Ping-Pong-Memory
```

## 3. Lint, Unit Tests, and Full Simulation

```bash
make lint   # Verilator --lint-only -Wall across all RTL (zero -Wno-* suppressions)
make test   # Compiles and runs all 5 unit testbenches via Icarus Verilog
make sim    # Generates 1,008 multi-K vectors, runs accelerator_tb, compares INT32 results
```

To run both Icarus Verilog and Verilator (`--assert --coverage`) end-to-end:
```bash
bash scripts/regress.sh
```

To dump waveforms (`accelerator.vcd`) for GTKWave:
```bash
vvp sim.vvp +DUMP_VCD
gtkwave accelerator.vcd &
```

## 4. ASIC Synthesis, STA, and P&R (`synth/`)

- **Synthesis (Yosys + SKY130):**
  ```bash
  make synth   # Runs yosys -c synth/synth.tcl -> writes synth_netlist.v
  ```
  `synth/synth.tcl` resolves `$PDK_ROOT` automatically or searches `~/.volare`.

- **Static Timing Analysis (OpenSTA, unexecuted in audit environment):**
  ```bash
  sta synth/sta.tcl
  ```
  Outputs timing and power reports to `reports/` (requires `sta` installed and `synth_netlist.v` generated).

- **Place & Route (OpenROAD, unexecuted in audit environment):**
  ```bash
  openroad -exit synth/openroad_flow.tcl
  ```
  Writes routed DEF/Verilog to `openroad/` and reports to `reports/` (requires `openroad` installed).

- **PPA Summary:**
  ```bash
  python3 scripts/extract_ppa.py
  ```
