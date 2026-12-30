# ASIC synthesis and physical design

This design was synthesized and routed on the SKY130 high-density standard-cell library (`sky130_fd_sc_hd__tt_025C_1v80`) at a 100 MHz target clock (`10.0 ns` period, `0.5 ns` clock uncertainty).

## Summary of measured numbers

Every metric below comes directly from the committed report files in `reports/`:

| Metric | Value | Source file |
|---|---|---|
| Synthesized standard cells | `69,793` cells | `reports/synth_stats.txt` |
| Synthesized standard-cell area | `592,694.69 um^2` (`24.52%` sequential) | `reports/synth_stats.txt` |
| Pre-route unbuffered slack (diagnostic only) | `-321.160 ns` (`-321.16 ns` WNS, unbuffered netlist) | `reports/sta_setup.rpt` |
| Die dimensions | `1,167.65 x 1,167.65 um` (`~1.36 mm^2`) | `reports/openroad_utilization.txt` |
| Post-route standard-cell area | `709,389 um^2` (`54%` utilization) | `reports/openroad_utilization.txt` |
| Detailed route wirelength and vias | `1,794,736 um`, `515,355` vias | `reports/openroad_utilization.txt` |
| Detailed route DRC violations | `0` violations | `reports/openroad_drc.rpt`, `reports/openroad_utilization.txt` |
| OpenRCX extracted parasitics | `75,792` nets, `360,712` rsegs, `607,006` ccs | `reports/openroad_utilization.txt` |
| Post-route worst setup slack (`tt_025C_1v80` only) | `+0.284 ns` (no setup violations, `TNS = 0.00 ns`) | `reports/openroad_setup.rpt`, `reports/openroad_wns.rpt`, `reports/openroad_utilization.txt` |
| Post-route worst hold slack (`tt_025C_1v80` only) | `+0.102 ns` (`-hold_margin 0.10`; typical corner only, not signed off) | `reports/openroad_hold.rpt`, `reports/openroad_whs.rpt` |
| Post-route power estimate (`tt_025C_1v80`, 100 MHz) | `46.0 mW` (`56.4%` sequential, `41.7%` clock, `1.9%` combinational) | `reports/openroad_power.rpt` |

## Synthesis (`synth/synth.tcl`)

`make synth` runs Yosys (`0.71+77` locally) across all RTL files under `rtl/`. When SKY130A is installed, `dfflibmap` and `abc` map the design onto `sky130_fd_sc_hd__tt_025C_1v80.lib` and strip structural `signed` port/wire qualifiers from `synth_netlist.v` so OpenSTA and OpenROAD parse the netlist cleanly. When no SKY130 PDK is available, `synth/synth.tcl` falls back to technology-independent generic Yosys synthesis.

Because no OpenRAM SRAM macro is wired into `ping_pong_buffer.sv`, synthesis infers flip-flops for the double buffers (`6,235` sequential cells total across `dfxtp_1` and `edfxtp_1`), and `systolic_array` accounts for most of the combinational and sequential area with zero inferred latches.

## Pre-route timing diagnostic (`synth/sta.tcl`)

`synth/constraints.sdc` defines a `10.0 ns` clock period on `clk`, `0.5 ns` clock uncertainty, and `2.0 ns` input/output delays on all AXI and reset ports.

Running `sta synth/sta.tcl` directly on the unbuffered Yosys netlist is a pre-route diagnostic only, not a timing result: before placement and high-fanout buffering, `reports/sta_setup.rpt` reports a slack of `-321.160 ns` driven by two unbuffered high-fanout driver pins: `acc_ctrl_inst/_092_/Y` (`218.020 ns`, net `array_drain` / `internal_valid` driving the 64 PEs) and `axi_out_inst/_2324_/Y` (`106.252 ns`, net `_0518_` inside `axi_stream_output`).

## Place and route (`synth/openroad_flow.tcl`)

`openroad -threads 4 -no_splash -exit synth/openroad_flow.tcl` executes a complete OpenROAD `v2.0-17598` flow on SKY130A (`sky130_fd_sc_hd__nom.tlef`, `sky130_fd_sc_hd.lef`, and `sky130_fd_sc_hd__tt_025C_1v80.lib`), marking cells listed in SKY130 `drc_exclude.cells` and `*probe*` as `dont_use`:

1. Floorplan and tracks: 45% initial utilization (`1.0` aspect ratio, `10 um` core margin, `unithd` site), giving a `1,167.65 x 1,167.65 um` die.
2. Pin placement, tap cells, endcaps, and PDN: Places I/O pins on `met2`/`met3`, inserts tap and decap cells, and builds the `met1`/`met4`/`met5` power grid (`VDD`/`VSS`).
3. Tie cells, buffer repair, and placement: Inserts `sky130_fd_sc_hd__conb_1` tie cells, runs `repair_design` (buffering the high-fanout `array_drain` and skid control nets), and runs timing- and routability-driven global and detailed placement (`49%` utilization).
4. Clock tree synthesis and repair: Builds the clock tree with `sky130_fd_sc_hd__clkbuf_{1,2,4,8}`, propagates clocks, and runs setup/hold `repair_timing -setup -hold -hold_margin 0.10` (`4,620` hold buffers inserted, raising utilization from `49%` to `54%`, vs `698` hold buffers / `51%` without `-hold_margin`).
5. Global/detailed routing, OpenRCX extraction, and STA: Routes on `met1`-`met5` with `0` DRC violations, extracts parasitics with `rules.openrcx.sky130A.nom.magic` to `openroad/route.spef`, and writes post-route `route.def`, `route.v`, and the summary reports in `reports/`. Total measured runtime on 4 threads was `46m52.579s`.

## Scope and missing checks

Post-route timing (`+0.284 ns` setup slack, `+0.102 ns` hold slack) and power (`46.0 mW` estimate) are evaluated at the **typical corner only** (`tt_025C_1v80`). Slow (`ss`) and fast (`ff`) PVT corners, Magic GDS/DRC, Netgen LVS, IR drop, and FPGA synthesis/implementation were not run.
