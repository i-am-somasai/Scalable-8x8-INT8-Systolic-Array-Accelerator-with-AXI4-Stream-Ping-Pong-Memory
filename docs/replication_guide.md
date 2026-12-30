# Replication guide

Step-by-step instructions to reproduce every simulation, synthesis, P&R, timing, and physical verification result from a fresh machine.

## 1. Required tools and versions used

| Tool | Version used locally | Source | Required for |
|---|---|---|---|
| `iverilog` / `vvp` | `14.0 (devel)` *(CI uses Ubuntu apt `12.0`)* | [OSS CAD Suite](https://github.com/YosysHQ/oss-cad-suite-build) or `apt install iverilog` | `make test`, `make sim`, `make sim-requant`, `scripts/regress.sh` |
| `verilator` | `5.055 devel` *(CI uses Ubuntu apt)* | OSS CAD Suite or `apt install verilator` | `make lint`, `scripts/regress.sh` |
| `yosys` | `0.71+77` *(CI uses Ubuntu apt)* | OSS CAD Suite or `apt install yosys` | `make synth` |
| `python3` / `numpy` | `3.14.9` / `2.5.5` *(pure-Python fallback works without NumPy)* | System Python + `requirements.txt` | Vector generation and comparison |
| `openroad` / `sta` | `v2.0-17598-ga008522d8` / OpenSTA `2.6.0` | Precision Innovations Ubuntu 22.04 `.deb` (`2024-12-14`) | `synth/sta.tcl`, `synth/openroad_flow.tcl`, `synth/sta_corners.tcl` |
| `magic` | `8.3.722` | Built from [RTimothyEdwards/magic](https://github.com/RTimothyEdwards/magic) | `synth/gds_lvs.sh` (GDS, DRC, extraction) |
| `netgen` | `1.5.337` | Built from [RTimothyEdwards/netgen](https://github.com/RTimothyEdwards/netgen) *(on GCC 15+, pass `CFLAGS="-std=gnu17 -O2 -fPIC"`)* | `synth/gds_lvs.sh` (LVS) |
| SKY130A PDK | `0fe599b2afb6708d281543108caf8310912f54af` | Installed via `volare` under `~/.volare/volare/sky130/versions/*/sky130A` | SKY130 synthesis, STA, P&R, DRC, LVS |

*(Do not use `sudo apt install netgen` on Ubuntu — that package is a 3D mesh generator, not Tim Edwards's LVS tool.)*

## 2. Clone and environment setup

```bash
git clone https://github.com/i-am-somasai/Scalable-8x8-INT8-Systolic-Array-Accelerator-with-AXI4-Stream-Ping-Pong-Memory.git
cd Scalable-8x8-INT8-Systolic-Array-Accelerator-with-AXI4-Stream-Ping-Pong-Memory

# Adjust these paths to match your local installs:
export PATH="$HOME/oss-cad-suite/bin:$PATH"
source "$HOME/tools/environment"   # adds openroad and sta to PATH
```

## 3. Run simulation and lint checks (~1 min total)

| Step | Command | Expected pass line | Approx. time |
|---|---|---|---|
| Lint | `make lint` | Exit 0, zero warnings (`Verilator --lint-only -Wall`) | `<1 s` |
| Unit tests | `make test` | All 7 testbenches print `PASSED` | `~2 s` |
| System sim (INT32) | `make sim` | `TEST PASSED: RTL matches Golden Model perfectly.` (`1008` txns) | `~10 s` |
| Requant sim (`RELU_EN=0`) | `make sim-requant RELU_EN=0` | `TEST PASSED: RTL matches Golden Model perfectly.` | `~10 s` |
| Requant sim (`RELU_EN=1`) | `make sim-requant RELU_EN=1` | `TEST PASSED: RTL matches Golden Model perfectly.` | `~10 s` |
| Full regression + SVA | `bash scripts/regress.sh` | `=== REGRESSION PASSED ===` | `~30 s` |

## 4. Run synthesis and pre-route diagnostic STA (<5 s)

```bash
make synth           # ~2 s -> synth_netlist.v (69,793 cells, 592,694.69 um^2 on SKY130A)
sta synth/sta.tcl    # <1 s -> reports/sta_setup.rpt (-321.160 ns unbuffered diagnostic only)
```

If SKY130A is absent, `make synth` falls back to generic technology-independent synthesis.

## 5. Run OpenROAD P&R and multi-corner STA (~45 min)

```bash
openroad -threads 4 -no_splash -exit synth/openroad_flow.tcl   # ~45 min
openroad -no_splash -exit synth/sta_corners.tcl                # ~25 s (uses route_pre_fill.odb)
```

Stage 0 enforces `Top-level port check: 328 ports, 0 disconnected.`. Stage 8 prints `report_parasitic_annotation` before and after `extract_parasitics`, saves `openroad/route_pre_fill.odb`, inserts `114,886` `fill_*` fillers, and exports `route.def`, `route.v`, `route_pwr.v`, `route.spef`, and `route.odb`.

## 6. Run Magic GDS stream-out, Magic DRC, and Netgen LVS (~28 min)

```bash
bash synth/gds_lvs.sh
```

`synth/gds_lvs.sh` auto-resolves `PDK_DIR`, sets `PDK_ROOT` (for `sky130A.magicrc`) and `MAGIC_EXT_USE_GDS=1` (for `sky130A_setup.tcl`), runs Magic GDS/DRC/extraction (`~27 min`), and runs Netgen LVS (`~17 s`) against `openroad/route_pwr.v`. To benchmark GDS stream-out alone (`~44 s`), run `SKIP_DRC=1 SKIP_EXT=1 bash synth/gds_lvs.sh`.

## 7. Tracked vs untracked outputs and expected results

- **Tracked:** `reports/synth_stats.txt`, `reports/sta_setup.rpt`, `reports/openroad_{drc,hold,power,setup,whs,wns}.rpt`, `reports/openroad_utilization.txt`, `reports/magic_drc_summary.txt`, `reports/netgen_lvs_summary.txt`.
- **Untracked (gitignored):** `synth_netlist.v`, `sim.vvp`, `sim_requant.vvp`, `verification/test_vectors/`, `openroad/{route.def,route.gds,route.odb,route_pre_fill.odb,route.spef,route.spice,route.v,route_pwr.v,magic_ext/}`, `reports/{magic_drc,netgen_lvs}.rpt`.

| Check | Expected final result |
|---|---|
| `make lint` / `make test` / `make sim` / `make sim-requant` | PASS (`7/7` unit TBs, `1,008` txns, 0 mismatches) |
| `make synth` (SKY130A) | `69,793` cells, `592,694.69 um^2`, 0 latches |
| `openroad_flow.tcl` (`tt_025C_1v80`, GRT RC) | `708,856 um^2` (`54%` util), `+0.037 ns` setup, `+0.103 ns` hold, `45.6 mW`, `0` OpenROAD DRC |
| `sta_corners.tcl` (GRT RC) | `tt`: `+0.037` / `+0.103 ns`; `ss`: `-8.934` / `-0.371 ns`; `ff`: `+3.596` / `-0.153 ns` |
| Magic DRC (`drc(full)`) | `COUNT = 1,041` (`1,040` `met3.6`, `1` `met2.1`, `0` N-well/HVI/tap) |
| Netgen LVS | `Circuits match uniquely.` (`76,167` devices, `76,238` nets, `0` top-level disc. pins) |
