# SKY130 SRAM macro feasibility study for `ping_pong_buffer`

This study evaluates whether replacing the flip-flop arrays in `rtl/memory/ping_pong_buffer.sv` with compiled SKY130 SRAM macros is worthwhile for the default 8x8 accelerator configuration. No RTL, flow scripts, or tests were modified.

## Recommendation

**Do not replace `ping_pong_buffer` with SKY130 SRAM macros at 8x8.** Revisit **only later** if the design adds large on-chip activation/weight scratchpads or deepens the tile buffers substantially (for example, `DEPTH >= 128–256` words per bank).

Key reasons from the measured data below:

- The smallest installed `1RW1R` macro (`sram_1rw1r_32_256_8_sky130`, 32 bits wide) requires **4 macro instances** to match the two independent 64-bit simultaneous read/write ping-pong buffers (`buf_a_inst` and `buf_b_inst`).
- Those 4 macros occupy **671,994.21 um^2** — **8.43x larger** than the synthesized flip-flop buffers (**79,701.44 um^2**) and **1.13x larger** than the entire design's standard-cell area (**592,694.69 um^2**).
- Only **2,048 bits** are needed out of **32,768 bits** provisioned (**93.75% wasted capacity**).
- Flow complexity increases significantly (macro placement, halos, `vccd1`/`vssd1` PDN straps, black-box liberty handling, behavioral Verilog models, and PDK dependencies in CI) for a large net area penalty.

## 1. Current buffer sizing from RTL and synthesis

From `rtl/memory/ping_pong_buffer.sv` and `rtl/top/systolic_accelerator_top.sv` (`ARRAY_ROWS = 8`, `ARRAY_COLS = 8`, `DATA_WIDTH = 8`, `AXIS_DATA_WIDTH = 64`):

| Property | Per `ping_pong_buffer` | Combined (`buf_a_inst` + `buf_b_inst`) |
|---|---|---|
| Banks | 2 (`bank0`, `bank1`) | 4 |
| Depth per bank | `DEPTH = 8` words | 8 words/bank (16 words/instance) |
| Word width | `WORD_WIDTH = 64` bits | 64 bits |
| Storage bits (array only) | `2 * 8 * 64 = 1,024` bits (128 B) | `2,048` bits (256 B) |
| Registered output bits (`rd_data`) | `64` bits | `128` bits |
| Total sequential flop bits | `1,088` bits | `2,176` bits |
| Write port | 1 (`wr_en`, `wr_addr[2:0]`, `wr_data[63:0]`, `load_bank_sel`) | 2 independent write ports |
| Read port | 1 synchronous (`rd_en`, `rd_addr[2:0]`, `rd_data[63:0]`, `compute_bank_sel`) | 2 independent read ports |
| Simultaneous read + write | Yes — ping-pong writes load bank while reading compute bank | Yes — both A and B overlap load and compute |

Synthesis share of the full chip (`reports/synth_stats.txt` and standalone Yosys command below):

```bash
PDK=/home/somasai/.volare/volare/sky130/versions/0fe599b2afb6708d281543108caf8310912f54af/sky130A
LIB="$PDK/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib"
yosys -p "
  read_verilog -sv rtl/memory/ping_pong_buffer.sv;
  hierarchy -check -top ping_pong_buffer -chparam WORD_WIDTH 64 -chparam DEPTH 8 -chparam ADDR_WIDTH 3;
  synth -top ping_pong_buffer;
  read_liberty -lib $LIB;
  dfflibmap -liberty $LIB;
  abc -liberty $LIB;
  opt_clean -purge;
  stat -liberty $LIB;
"
```

| Metric | Single `ping_pong_buffer` | Both instances | Full top (`systolic_accelerator_top`) | Buffer share |
|---|---|---|---|---|
| Cell count | `1,547` | `3,094` | `69,793` | **4.43%** |
| Total cell area | `39,850.720000 um^2` | `79,701.44 um^2` | `592,694.691200 um^2` | **13.45%** |
| Sequential cell area | `32,030.720000 um^2` (`80.38%`) | `64,061.44 um^2` | `145,319.372800 um^2` | **44.08%** |

Per-instance flip-flop breakdown from the Yosys `stat` output: `1,024` `sky130_fd_sc_hd__edfxtp_1` cells (storage banks, `30,749.44 um^2` / `3.07E+04` in Yosys summary) and `64` `sky130_fd_sc_hd__dfxtp_1` cells (`rd_data` register, `1,281.28 um^2` / `1.28E+03`).

## 2. Installed SKY130 SRAM macros on this machine

All four macros are already installed under:
`/home/somasai/.volare/volare/sky130/versions/0fe599b2afb6708d281543108caf8310912f54af/sky130A/libs.ref/sky130_sram_macros/`

No other OpenRAM or SRAM macro directory was found under `/home/somasai` (maxdepth 4), `/usr/share/pdk`, or `/opt`.

| Macro | Geometry (W x D) | Bits | Ports | LEF size (um) | `.lib` area (um^2) | `.lib` corners installed | Views present |
|---|---|---|---|---|---|---|---|
| `sky130_sram_1kbyte_1rw1r_32x256_8` | 32b x 256 | 8,192 | 1RW + 1R | `479.78 x 397.5` | `190,712.55` | `TT_1p8V_25C` only | `gds`, `lef` (26K), `lib`, `mag`, `maglef`, `spice`, `verilog` |
| `sky130_sram_1kbyte_1rw1r_8x1024_8` | 8b x 1024 | 8,192 | 1RW + 1R | `455.3 x 446.46` | `203,273.238` | `TT_1p8V_25C` only | `gds`, `lef` (13K), `lib`, `mag`, `maglef`, `spice`, `verilog` |
| `sky130_sram_2kbyte_1rw1r_32x512_8` | 32b x 512 | 16,384 | 1RW + 1R | `683.1 x 416.54` | `284,538.474` | `TT_1p8V_25C` only | `gds`, `lef` (26K), `lib`, `mag`, `maglef`, `spice`, `verilog` |
| `sram_1rw1r_32_256_8_sky130` | 32b x 256 | 8,192 | 1RW + 1R | `376.48 x 446.235` | `167,998.5528` | `FF_1p8V_25C`, `SS_1p8V_25C`, `TT_1p7V_25C`, `TT_1p8V_0C`, `TT_1p8V_25C`, `TT_1p8V_100C`, `TT_1p9V_25C` | `gds`, `lef` (24M), `lib`, `mag`, `maglef`, `spice`, `verilog` |

Port interface common to all four macros (from `verilog/*.v`):
- Port 0 (RW): `clk0`, `csb0`, `web0`, `wmask0[NUM_WMASKS-1:0]`, `addr0`, `din0`, `dout0`
- Port 1 (R): `clk1`, `csb1`, `addr1`, `dout1`
- Power pins (under `` `ifdef USE_POWER_PINS `` for the three `sky130_sram_*` macros; absent from `sram_1rw1r_32_256_8_sky130.v`): `vccd1`, `vssd1`

Command used to gather the inventory and LEF headers:
- `ls -lh $SRAM/{gds,lef,lib,maglef,spice,verilog}/`
- `grep -E "^\s*(MACRO|CLASS|ORIGIN|SIZE|SYMMETRY|SITE)\b" $SRAM/lef/*.lef`

## 3. Feasibility comparison against `ping_pong_buffer`

### 3.1 Port count and clock-edge behavior

- **Port match:** `1RW1R` matches a single `ping_pong_buffer` instance — Port 0 handles writes (`web0 = 0`) and Port 1 handles simultaneous reads, while the MSB of `addr0`/`addr1` selects `bank0` vs `bank1` (`load_bank_sel` / `compute_bank_sel`). Because `buf_a_inst` and `buf_b_inst` read/write concurrently on their own buses, they cannot share a single 32-bit or 64-bit macro port without stalling or serializing traffic.
- **Clock-edge caveat:** In the OpenRAM behavioral models (`verilog/sky130_sram_1kbyte_1rw1r_32x256_8.v` lines 50, 69, 84, 100, 108 and `verilog/sram_1rw1r_32_256_8_sky130.v` lines 40, 59, 74, 90, 98), inputs are sampled on `posedge clk` and `dout0`/`dout1` are updated on `negedge clk`. The `.lib` files correspondingly mark `dout0`/`dout1` as `timing_type : falling_edge`. Integrating them would require verifying the half-cycle path from `negedge clk` `dout1` into `array_feeder` (5 ns window at 100 MHz) and confirming reset/zero-masking with `rd_phase_q`.

### 3.2 Macro count, area, and wasted capacity

Each `ping_pong_buffer` requires a 64-bit word width; the widest installed macro is 32 bits, so each buffer requires **2 macros in parallel** (**4 macros total** for `buf_a_inst` + `buf_b_inst`). The `8x1024` macro would require 8 macros per buffer (16 total).

| Option | Macros needed | Total provisioned bits | Utilized bits | Wasted capacity | Macro area (um^2) | Ratio vs FF buffers (`79,701.44 um^2`) | Ratio vs whole chip std-cells (`592,694.69 um^2`) |
|---|---|---|---|---|---|---|---|
| Current flip-flop arrays | 0 | 2,048 (excl. `rd_data`) | 2,048 | 0% | `79,701.44` | `1.00x` | `0.13x` |
| 4x `sram_1rw1r_32_256_8_sky130` | 4 | 32,768 | 2,048 | **93.75%** | **`671,994.21`** | **`8.43x`** | **`1.13x`** |
| 4x `sky130_sram_1kbyte_1rw1r_32x256_8` | 4 | 32,768 | 2,048 | **93.75%** | **`762,850.20`** | **`9.57x`** | **`1.29x`** |
| 4x `sky130_sram_2kbyte_1rw1r_32x512_8` | 4 | 65,536 | 2,048 | **96.88%** | **`1,138,153.90`** | **`14.28x`** | **`1.92x`** |

### 3.3 Macro `.lib` timing vs 100 MHz (`10 ns` period)

Extracted from `$SRAM/lib/*.lib` (`time_unit : "1ns"`, `CELL_TABLE` transition indices `0.00125, 0.005, 0.04 ns`, load indices `0.00172, 0.00689, 0.02756 pF`):

| Library file | `minimum_period` (ns) | `min_pulse_width` (ns) | `dout1` `cell_rise` (ns, falling edge) | `setup_rising` (ns) | `hold_rising` (ns) |
|---|---|---|---|---|---|
| `sky130_sram_1kbyte_1rw1r_32x256_8_TT_1p8V_25C.lib` | `1.791` | `0.8955` | `0.339–0.484` | `0.103` | `-0.056` |
| `sky130_sram_1kbyte_1rw1r_8x1024_8_TT_1p8V_25C.lib` | `1.881` | `0.9405` | *(same table structure)* | `0.103` | `-0.056` |
| `sky130_sram_2kbyte_1rw1r_32x512_8_TT_1p8V_25C.lib` | `1.956` | `0.978` | *(same table structure)* | `0.103` | `-0.056` |
| `sram_1rw1r_32_256_8_sky130_TT_1p8V_25C.lib` | `0.119` | `0.0595` | `0.449–0.595` | `0.165` | `-0.052` |
| `sram_1rw1r_32_256_8_sky130_SS_1p8V_25C.lib` | `0.131` | `0.0655` | `0.494–0.654` | `0.165` | `-0.052` |
| `sram_1rw1r_32_256_8_sky130_FF_1p8V_25C.lib` | `0.107` | `0.0535` | `0.404–0.535` | `0.165` | `-0.052` |

Notes from the `.lib` files:
- All macros easily meet the 10 ns period (and the 5 ns half-cycle from `falling_edge` `dout1` to the next `posedge clk`).
- `cell_leakage_power` is listed as `0.0` (unit `1mW`) in all inspected `.lib` files, so leakage cannot be quantified from `.lib` alone.
- The `0.119 ns` `minimum_period` and `0.0595 ns` `min_pulse_width` in `sram_1rw1r_32_256_8_sky130` are far lower than the `1.791 ns` / `0.8955 ns` figures for `sky130_sram_1kbyte_1rw1r_32x256_8` despite identical geometry, indicating placeholder or uncalibrated OpenRAM characterization in the older macro.

### 3.4 Required flow and CI changes

Replacing `ping_pong_buffer` with macros would require:

1. **RTL:** A technology-specific wrapper (keeping a behavioral fallback for generic synthesis/non-PDK CI) mapping active-high `wr_en`/`rd_en` to active-low `csb0`/`web0`/`csb1`, tying `wmask0` all-ones, gating `dout1` to zero when `rd_en` is low, and handling `USE_POWER_PINS`.
2. **Simulation & regression:** Adding `$SRAM/verilog/*.v` to `Makefile` and `scripts/regress.sh`, handling `#(T_HOLD)`/`#(DELAY)` and `VERBOSE` `$display` noise, and dealing with Verilator lint/timing differences.
3. **Synthesis (`synth/synth.tcl`):** Black-boxing the macro module and reading the macro `.lib` alongside `sky130_fd_sc_hd`.
4. **OpenROAD (`synth/openroad_flow.tcl`):** Loading macro LEF/LIB (note `sram_1rw1r_32_256_8_sky130.lef` is 24 MB vs 26 KB for the newer macro), enlarging the die (`1,167.65 x 1,167.65 um` already holds the standard-cell design; adding `671,994–762,850 um^2` of hard blocks roughly doubles silicon area), placing macros with halos/routing blockages, and configuring macro PDN rings/straps for `vccd1`/`vssd1`.
5. **CI (`.github/workflows/ci.yml`):** Ubuntu apt packages do not include `sky130_sram_macros`, so CI would need either a guarded behavioral fallback (leaving the macro wrapper untested in CI) or PDK installation in CI.

## 4. When SRAM macros would make sense

Flip-flop buffers cost `39,850.72 um^2` per 1,024-bit `ping_pong_buffer` (`38.92 um^2/bit` including muxing and `rd_data`). The `sky130_sram_1kbyte_1rw1r_32x256_8` macro costs `190,712.55 um^2` per 8,192 bits (`23.28 um^2/bit`). Breakeven per 32-bit macro occurs near `190,712.55 / 38.92 ≈ 4,900` bits (~153 words of 32 bits, or ~77 words of 64 bits across two banks). That corresponds to `DEPTH >= 128` words per bank — **16x deeper** than the current `DEPTH = 8`. Until the architecture moves to large multi-kilobyte on-chip weight/activation scratchpads, flip-flop arrays are smaller, simpler, portable across PDK/generic flows, and easier to verify.
