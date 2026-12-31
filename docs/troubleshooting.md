# Troubleshooting

Common setup and tool issues encountered when running this repository, with causes and fixes. See [known_issues_and_lessons.md](known_issues_and_lessons.md) for the full project issue log.

## `systolic_array_2x2_tb` reads `X` on Icarus Verilog 12

- **Cause:** Icarus 12 does not propagate an unpacked-array output port into a `logic` array.
- **Fix:** Already fixed by declaring `acc_out` as `wire` in `tb/systolic_array_2x2_tb.sv` (commit `90118d9`).

## `sta: error while loading shared libraries: libtcl8.6.so`

- **Cause:** Running `sta` in a stripped environment (`env -i`) omits the `LD_LIBRARY_PATH` configured by OpenROAD's environment script.
- **Fix:** Always `source ~/tools/environment` (or your OpenROAD install's env script) inside the shell before calling `sta` or `openroad`.

## Magic fails with `Could not find file '.../volare/sky130/build/.../sky130A.tech'`

- **Cause:** `sky130A.magicrc` reads `$env(PDK_ROOT)` and falls back to Volare's build-time path when `PDK_ROOT` is unset.
- **Fix:** `synth/gds_lvs.sh` exports `PDK_ROOT="$(dirname "$PDK_DIR")"` automatically. If calling Magic directly, export `PDK_ROOT` first.

## `netgen` build fails on GCC 15+ (`conflicting types for 'EquivalentNode'`)

- **Cause:** Newer GCC defaults to C23 (`-std=gnu23`), which rejects `netgen`'s older C prototypes in `netcmp.h` and `xilinx.c`.
- **Fix:** Rebuild with `./configure --prefix=/usr/local CFLAGS="-std=gnu17 -O2 -fPIC"`. Also do not install Ubuntu's `apt install netgen` (that is a 3D mesh generator, not LVS).

## `read_spef` prints thousands of `STA-1648`/`STA-1650` `not found` warnings

- **Cause:** OpenROAD `v2.0-17598`'s `read_spef` fails to match Yosys-flattened instance names containing `/` inside `openroad/route.spef`, leaving most drivers unannotated.
- **Fix:** Use `synth/sta_corners.tcl`, which reads `openroad/route_pre_fill.odb` directly and recomputes nominal global-route parasitics without a SPEF round-trip.

## `extract_parasitics` does not change Stage 8 slack

- **Cause:** In OpenROAD `v2.0-17598`, `extract_parasitics` exports `openroad/route.spef` without annotating OpenSTA's timing graph (confirmed via `report_parasitic_annotation`).
- **Fix:** Treat Stage 8 and `sta_corners.tcl` timing as nominal **global-route RC estimates**, not OpenRCX signoff.

## OpenROAD severs `s_axis_tdata` when reading unflattened `synth_netlist.v`

- **Cause:** Submodule feedthrough `assign`s (`wr_data_a/b = s_axis_tdata` in `axi_stream_input`) triggered disconnected top-level ports in OpenROAD `v2.0-17598`, even causing a false LVS match because both `route.def` and `route_pwr.v` inherited the broken DB.
- **Fix:** Already fixed in `synth/synth.tcl` (`flatten` after `stat -liberty`) and guarded by the Stage 0 OpenDB port check in `synth/openroad_flow.tcl` (commit `ddf05ee`).

## `scripts/regress.sh` fails after running `make sim-requant`

- **Cause:** `make sim-requant` overwrites `verification/test_vectors/C_exp.hex` with 8-bit packed outputs, which mismatch the default 32-bit `accelerator_tb` run if reused.
- **Fix:** `scripts/regress.sh` now regenerates default vectors with `python3 python/generate_vectors.py` before running.
