# Changelog

All notable changes to this repository are documented here in [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) style, derived from `git log` and repository tags.

## [Unreleased]

## [v1.2.0] - 2026-12-30

> **Note:** Results published with `v1.0` to `v1.1.0` (post-route area, timing, power, DRC, and earlier LVS) were measured on a netlist where `s_axis_tdata[0..63]` were disconnected and are superseded by `v1.2.0`.

### Added
- `synth/sta_corners.tcl`: Multi-corner STA script reading `openroad/route_pre_fill.odb` for `tt_025C_1v80`, `ss_100C_1v60`, and `ff_n40C_1v95`.
- `synth/gds_lvs.sh`, `synth/magic_gds_drc_ext.tcl`, and `synth/netgen_lvs.tcl`: Magic GDS stream-out, `drc(full)`, LVS SPICE extraction, and Netgen LVS scripts.
- `reports/magic_drc_summary.txt` and `reports/netgen_lvs_summary.txt`: Compact summaries of Cycle 2 Magic DRC (`1,041` entries, `0` N-well/HVI/tap) and Netgen LVS (`Circuits match uniquely.`, `0` top-level disconnected pins).
- CI step running `make sim-requant RELU_EN=0` and `make sim-requant RELU_EN=1` in `.github/workflows/ci.yml`.
- Documentation: `docs/known_issues_and_lessons.md`, `docs/overview.md`, `docs/replication_guide.md`, `docs/troubleshooting.md`, `CHANGELOG.md`, Mermaid diagrams, worked 2x2 example, top-level interface table, and dynamic CI status badge.

### Changed
- `synth/openroad_flow.tcl`: Added Stage 0 disconnected-port check, `detailed_route -clean_patches`, `report_parasitic_annotation` before/after `extract_parasitics`, `filler_placement` (`fill_8/4/2/1`), `global_connect`, `write_verilog -include_pwr_gnd openroad/route_pwr.v`, and `write_db` (`route_pre_fill.odb`, `route.odb`).
- `synth/synth.tcl`: Added `flatten` after `stat -liberty` to keep `69,793` cells while preventing OpenROAD from severing `s_axis_tdata` feedthroughs.
- Re-baselined `reports/openroad_*` and docs to Cycle 2 measured metrics (`708,856 um^2`, `54%` util, `+0.037 ns` setup, `+0.103 ns` hold, `45.6 mW`, `0` OpenROAD DRC).
- `.gitignore`: Added `openroad/*.gds`, `openroad/*.spice`, and `openroad/magic_ext/`.

### Fixed
- Severed `s_axis_tdata[0..63]` ports caused by unflattened `axi_stream_input` feedthroughs in OpenROAD `v2.0-17598`.
- `98,610` Magic N-well/HVI/tap-distance DRC entries eliminated by `filler_placement`.
- Stale `6`-testbench counts, SRAM recommendation contradictions, and missing `output_requant`/`sram_feasibility` doc links.

## [v1.1.0] - 2026-12-30

Merged at `60c907f` (combining `agent/output-requant`, `agent/sram-study`, and `agent/hold-margin`).

### Added
- Optional `rtl/axi/output_requant.sv` stage (`REQUANT_EN`, `REQUANT_SHIFT`, `RELU_EN`), off by default, with `tb/output_requant_tb.sv`, Python golden-model support, and `make sim-requant`.
- `docs/sram_feasibility.md` evaluating SKY130 SRAM macros for `ping_pong_buffer` (recommends not replacing at 8x8).

### Changed
- `synth/openroad_flow.tcl`: Added `-hold_margin 0.10` to `repair_timing -setup -hold` (widening typical-corner hold slack from `+0.001 ns` to `+0.102 ns` in that run).

## [v1.0.1] - 2026-12-29

Merged PR #1 (`b97f006`).

### Fixed
- `tb/systolic_array_2x2_tb.sv`: Declared `acc_out` as `wire` for Icarus Verilog 12 compatibility.
- `.github/workflows/ci.yml`: Added `make test` step before `make sim`.
- `rtl/pe/systolic_pe.sv`: Removed debug `became X` display block.
- Aligned tool-version, CI, and hold-margin wording across docs.

## [v1.0] - 2026-11-27

Tagged at `88f529e`.

### Added
- Parameterized square INT8 output-stationary systolic array accelerator (`rtl/`), dual-bank ping-pong buffers, AXI4-Stream interfaces with output skid buffer, and Python golden model (`python/`).
- Unit and full-system testbenches (`tb/`), including `array_feeder_tb.sv` and Verilator regression script (`scripts/regress.sh`).
- SKY130 Yosys synthesis (`synth/synth.tcl`), pre-route STA diagnostic (`synth/sta.tcl`, `reports/sta_setup.rpt`), OpenROAD P&R flow (`synth/openroad_flow.tcl`), and committed baseline reports (`reports/`).
- MIT `LICENSE` and initial `README.md` / `docs/`.
