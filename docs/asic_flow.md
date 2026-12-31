# ASIC synthesis and physical design

This design was synthesized and routed on the SKY130 high-density standard-cell library (`sky130_fd_sc_hd__tt_025C_1v80`) at a 100 MHz target clock (`10.0 ns` period, `0.5 ns` clock uncertainty).

## Summary of measured numbers

> **Note:** Results published with `v1.0` to `v1.1.0` (post-route area, timing, power, DRC, and earlier LVS) were measured on a netlist where `s_axis_tdata[0..63]` were disconnected and are superseded by `v1.2.0`.

Every metric below comes directly from the committed report files in `reports/`:

| Metric | Value | Source file |
|---|---|---|
| Synthesized standard cells | `69,793` cells | `reports/synth_stats.txt` |
| Synthesized standard-cell area | `592,694.69 um^2` (`24.52%` sequential) | `reports/synth_stats.txt` |
| Pre-route unbuffered slack (diagnostic only) | `-321.160 ns` (`-321.16 ns` WNS, unbuffered netlist) | `reports/sta_setup.rpt` |
| Die dimensions | `1,167.65 x 1,167.65 um` (`~1.36 mm^2`) | `reports/openroad_utilization.txt` |
| Post-route standard-cell area (pre-filler) | `708,856 um^2` (`54%` utilization; `114,886` filler cells added afterward) | `reports/openroad_utilization.txt` |
| Detailed route wirelength and vias | `1,780,601 um`, `512,060` vias | `reports/openroad_utilization.txt` |
| OpenROAD detailed-route DRC | `0` violations *(LEF check only)* | `reports/openroad_drc.rpt`, `reports/openroad_utilization.txt` |
| OpenRCX extracted parasitics (`route.spef`) | `75,583` nets, `360,997` rsegs, `595,047` ccs *(exported; see note below)* | `reports/openroad_utilization.txt` |
| Post-route worst setup slack (`tt_025C_1v80`, GRT RC) | `+0.037 ns` (`TNS = 0.00 ns`, `Fmax ≈ 100.37 MHz`) | `reports/openroad_setup.rpt`, `reports/openroad_wns.rpt`, `reports/openroad_utilization.txt` |
| Post-route worst hold slack (`tt_025C_1v80`, GRT RC) | `+0.103 ns` (`-hold_margin 0.10`, `4,578` hold buffers) | `reports/openroad_hold.rpt`, `reports/openroad_whs.rpt` |
| Post-route power estimate (`tt_025C_1v80`, 100 MHz) | `45.6 mW` (`56.8%` sequential, `41.2%` clock, `1.9%` combinational) | `reports/openroad_power.rpt` |
| GDS stream-out (`openroad/route.gds`) | `146 MB` (untracked) | `synth/gds_lvs.sh` |
| Magic full DRC (`drc(full)`) | `1,041` entries (`1,040` `met3.6` / `260` 1 µm clusters, `1` `met2.1`, `0` N-well/HVI/tap) | `reports/magic_drc_summary.txt` |
| Netgen LVS (`route.spice` vs `route_pwr.v`) | **`Circuits match uniquely.`** (`76,167` devices, `76,238` nets, `0` top-level disc. pins) | `reports/netgen_lvs_summary.txt` |

## Synthesis (`synth/synth.tcl`)

`make synth` runs Yosys (`0.71+77` locally) across all RTL files under `rtl/`. When SKY130A is installed, `dfflibmap` and `abc` map the design onto `sky130_fd_sc_hd__tt_025C_1v80.lib`, print `stat -liberty` (`69,793` cells, `592,694.69 um^2`), run `flatten` so OpenROAD `v2.0-17598` does not sever submodule feedthrough `assign`s (such as `axi_stream_input`'s `wr_data_a/b = s_axis_tdata`), and strip structural `signed` qualifiers from `synth_netlist.v`. When no SKY130 PDK is available, `synth/synth.tcl` falls back to technology-independent generic Yosys synthesis.

Because no OpenRAM SRAM macro is wired into `ping_pong_buffer.sv`, synthesis infers flip-flops for the double buffers (`6,235` sequential cells total across `dfxtp_1` and `edfxtp_1`), and `systolic_array` accounts for most of the combinational and sequential area with zero inferred latches.

## Pre-route timing diagnostic (`synth/sta.tcl`)

`synth/constraints.sdc` defines a `10.0 ns` clock period on `clk`, `0.5 ns` clock uncertainty, and `2.0 ns` input/output delays on all AXI and reset ports.

Running `sta synth/sta.tcl` directly on the unbuffered Yosys netlist is a pre-route diagnostic only, not a timing result: before placement and high-fanout buffering, `reports/sta_setup.rpt` reports a slack of `-321.160 ns` driven by two unbuffered high-fanout driver pins: `acc_ctrl_inst/_092_/Y` (`218.020 ns`, net `array_drain` / `internal_valid` driving the 64 PEs) and `axi_out_inst/_2324_/Y` (`106.252 ns`, net `_0518_` inside `axi_stream_output`).

## Place and route (`synth/openroad_flow.tcl`)

`openroad -threads 4 -no_splash -exit synth/openroad_flow.tcl` executes a complete OpenROAD `v2.0-17598` flow on SKY130A (`sky130_fd_sc_hd__nom.tlef`, `sky130_fd_sc_hd.lef`, and `sky130_fd_sc_hd__tt_025C_1v80.lib`), marking cells listed in SKY130 `drc_exclude.cells` and `*probe*` as `dont_use`:

1. Floorplan and tracks: 45% initial utilization (`1.0` aspect ratio, `10 um` core margin, `unithd` site), giving a `1,167.65 x 1,167.65 um` die.
2. Pin placement, tap cells, endcaps, and PDN: Places I/O pins on `met2`/`met3`, inserts tap and decap cells, and builds the `met1`/`met4`/`met5` power grid (`VDD`/`VSS`).
3. Tie cells, buffer repair, and placement: Inserts `sky130_fd_sc_hd__conb_1` tie cells, runs `repair_design` (buffering the high-fanout `array_drain` and skid control nets), and runs timing- and routability-driven global and detailed placement (`49%` utilization).
4. Clock tree synthesis and repair: Builds the clock tree with `sky130_fd_sc_hd__clkbuf_{1,2,4,8}`, propagates clocks, and runs `repair_timing -setup -hold -hold_margin 0.10` (`4,578` hold buffers inserted, raising utilization from `49%` to `54%`, vs `698` hold buffers / `51%` without `-hold_margin`).
5. Global/detailed routing, OpenRCX export, fillers, and STA: Routes on `met1`-`met5` with `-clean_patches` (`0` OpenROAD DRC violations), runs `report_parasitic_annotation` before and after `extract_parasitics` (both report `653` unannotated drivers — confirming Stage 8 reports use **Stage 7's `estimate_parasitics -global_routing`**, not the exported `route.spef`), writes `openroad/route_pre_fill.odb`, places `114,886` `sky130_fd_sc_hd__fill_{8,4,2,1}` fillers and runs `global_connect`, then writes `route.def`, plain `route.v`, powered `route_pwr.v` (`-include_pwr_gnd`), and `route.odb`. Stage 0 also checks all `328` top-level ports for connectivity (`0` disconnected). Total measured runtime on 4 threads was `44m56.005s`.

## Multi-corner STA (`synth/sta_corners.tcl`)

`openroad -no_splash -exit synth/sta_corners.tcl` loads `openroad/route_pre_fill.odb`, defines corners `tt`, `ss`, and `ff`, applies `synth/constraints.sdc` with `set_propagated_clock [all_clocks]`, and recomputes nominal global-route parasitics so all three corners share the exact same RC estimator as Stage 8 (no `read_spef` round-trip, avoiding `STA-1648`/`STA-1650` warnings on flattened names).

**Limitation:** RC parasitics are the **nominal** global-route estimates, not multi-corner RC extraction.

| Corner | Liberty file | Worst setup slack (`max`) | Est. `Fmax` (`10 - slack`) | Worst hold slack (`min`) | Worst hold path |
|---|---|---:|---:|---:|---|
| `tt` | `sky130_fd_sc_hd__tt_025C_1v80.lib` | `+0.037 ns` (MET) | `100.37 MHz` | `+0.103 ns` (MET) | `_102015_` -> `_109895_` |
| `ss` | `sky130_fd_sc_hd__ss_100C_1v60.lib` | `-8.934 ns` (VIOLATED) | `52.82 MHz` | `-0.371 ns` (VIOLATED) | `s_axis_tdata[18]` -> `_129287_` |
| `ff` | `sky130_fd_sc_hd__ff_n40C_1v95.lib` | `+3.596 ns` (MET) | `156.15 MHz` | `-0.153 ns` (VIOLATED) | `_102983_` -> `_110863_` |

All three corners share the same worst setup path (`_063545_` -> `_064594_`). The `tt` row matches `reports/openroad_setup.rpt` (`+0.037 ns`) and `reports/openroad_hold.rpt` (`+0.103 ns`) exactly (`0.000 ns` diff).

## Physical verification (`synth/gds_lvs.sh`)

`bash synth/gds_lvs.sh` runs Magic `8.3.722` (`synth/magic_gds_drc_ext.tcl`) and Netgen `1.5.337` (`synth/netgen_lvs.tcl`) with `PDK_ROOT` and `MAGIC_EXT_USE_GDS=1` exported automatically:

- **GDS stream-out:** `openroad/route.gds` (`146 MB`, untracked). Total Magic runtime (GDS + `drc(full)` + SPICE extraction) was `1,645 s` (`27m 25s`).
- **Magic DRC (`drc(full)`, euclidean on):** `COUNT = 1,041` raw coordinate entries ([reports/magic_drc_summary.txt](../reports/magic_drc_summary.txt)), down from `99,497` before `filler_placement`:
  - `1,040` `met3.6` (Metal3 minimum area < `0.24 um^2`, across `260` unique 1 µm clusters from `M2M3_PR`/`M3M4_PR` stacked-via sliver edges not flagged by OpenROAD's LEF check).
  - `1` `met2.1` (Metal2 width < `0.14 um` at `(506.160, 1076.400) - (506.230, 1076.470)`).
  - `0` N-well, HVI, or tap-distance violations (`hvi.5`, `nwell.2a`, `nwell.4`, `LU.3`, `nwell.1` all dropped to `0` after `filler_placement`).
- **Netgen LVS (`17 s`):** Verdict **`Final result: Circuits match uniquely.`** ([reports/netgen_lvs_summary.txt](../reports/netgen_lvs_summary.txt)). `76,167` devices and `76,238` nets match identically on both sides with `0` top-level disconnected pins and `0` mismatches. `sky130_fd_sc_hd__fill_*` and `tapvpwrvgnd_*` are ignored consistently under `MAGIC_EXT_USE_GDS=1`, `conb_1`'s unused `VPB`/`VNB` pins match on both sides, and `sky130_fd_pr__*` primitives are matched as black-box placeholders.

## Scope and missing checks

Stage 8 timing (`+0.037 ns` setup, `+0.103 ns` hold at `tt`) and multi-corner checks (`ss`/`ff`) use **nominal global-route RC estimates**, not multi-corner OpenRCX/SPEF signoff (OpenROAD `v2.0-17598`'s `extract_parasitics` did not annotate OpenSTA's timing graph, and re-reading `route.spef` triggers `STA-1648`/`STA-1650` warnings on flattened names). Timing does **not** close at `ss` (`-8.934 ns` setup, `-0.371 ns` hold) or `ff` (`-0.153 ns` hold). Magic DRC has `1,041` remaining entries (`met3.6` and `1` `met2.1`). IR drop and FPGA synthesis/implementation were not run.
