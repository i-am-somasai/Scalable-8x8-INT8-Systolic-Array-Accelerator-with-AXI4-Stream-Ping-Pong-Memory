# Verification

Verification uses seven unit testbenches under `make test`, a full system AXI4-Stream testbench (`tb/accelerator_tb.sv`, plus `make sim-requant` for the optional INT8 output scaling mode), a Python golden model with a pure-Python fallback, and Verilator runtime checks (`--assert --coverage`). Local results were run with `Icarus Verilog 14.0`, `Verilator 5.055`, `Python 3.14.9`, and `numpy 2.5.5`; CI runs `make lint`, `make test`, `make sim`, and `make synth` using Ubuntu's apt-packaged tool versions.

## Python golden model

`python/golden_model.py` provides `compute_systolic_matmul(A, B)` using NumPy (`np.dot(A.astype(np.int32), B.astype(np.int32))`) when installed and falling back automatically to integer Python loops when NumPy is absent.

```text
  python/generate_vectors.py
           |
           +--> verification/test_vectors/A.hex       --+
           +--> verification/test_vectors/B.hex       --+--> accelerator_tb (iverilog or Verilator)
           +--> verification/test_vectors/K_tiles.hex --+              |
           |                                                           v
           +--> verification/test_vectors/C_exp.hex       verification/test_vectors/C_rtl.hex
                        |                                              |
                        +----------> python/compare_results.py <-------+
                                                |
                                                v
                                           PASS / FAIL
```

`python/generate_vectors.py` emits 1,008 transactions totaling 2,552 K-tiles:

- 8 directed cases (`K` in `1..4`) covering boundary signed extremes (`+127 * -128`, `-128 * -128`, `+127 * +127`) and zeros.
- 1,000 randomized multi-K transactions over uniform signed INT8 values in `[-128, 127]` with `K` in `1..4`.
- Matrix `A` columns and matrix `B` rows are written to `A.hex` and `B.hex`, `K_tiles.hex` stores hexadecimal tile counts, and `C_exp.hex` orders expected INT32 rows bottom-to-top to match drain order. Committed 8-transaction smoke vectors also live in `verification/golden_vectors/`.

## Unit and system testbenches

`make test` builds and runs seven Icarus Verilog unit testbenches:

- `tb/pe_tb.sv`: Positive, negative, boundary INT8 MACs, `clear`, stall (`en = 0`), and `drain`.
- `tb/systolic_array_2x2_tb.sv`: 2x2 skewed wavefront stimulus and row-by-row drain check.
- `tb/systolic_array_tb.sv`: 8x8 parameterized `systolic_array` verification (`Sequential * Identity` and `All 1s * All 1s`).
- `tb/ping_pong_tb.sv`: Dual-bank load/compute overlap and `is_last` flag propagation (exits non-zero on failure).
- `tb/axi_stream_tb.sv`: Input FSM loading (`load_done`/`load_is_last`) and output 2-entry skid buffer backpressure and `TLAST` flush.
- `tb/array_feeder_tb.sv`: Triangular skew (`0..7` cycles) and stall behavior across `array_feeder`.
- `tb/output_requant_tb.sv`: Bypass mode (`REQUANT_EN=0`), exact `-128`/`127` bounds, saturation, rounding ties, `INT32_MAX` non-wrapping, and `RELU_EN`.

`make sim-requant` runs `tb/accelerator_tb.sv` with `REQUANT_EN=1` (configurable `REQUANT_SHIFT` and `RELU_EN`) and checks packed INT8 output rows against `python/generate_vectors.py --requant-en` and `python/compare_results.py --pack-width 8`.

`tb/accelerator_tb.sv` is parameterized (`ARRAY_ROWS`, `ARRAY_COLS`) and tested at `4x4`, `8x8`, `16x16`, and `21x21`. It runs three mid-flight synchronous reset checks (mid-`LOAD_A`, mid-`COMPUTE`, and mid-`DRAIN`, checking that `m_axis_tvalid` remains low afterward), then drives all 1,008 transactions with randomized `s_axis_tvalid` bubbles, inter-tile pauses, and `m_axis_tready` backpressure.

## Assertions and cover properties

Icarus Verilog `14.0` ignores concurrent assertions, so assertion and coverage blocks are wrapped in `` `ifndef __ICARUS__ `` and run under `verilator --assert --coverage` via `bash scripts/regress.sh`:

- 7 `assert property` checks:
  - `rtl/axi/axi_stream_input.sv`: `p_tdata_stable`, `p_tlast_stable`
  - `rtl/axi/axi_stream_output.sv`: `p_tdata_stable`, `p_tlast_stable`
  - `rtl/control/accelerator_controller.sv`: `p_array_clear`
  - `rtl/top/systolic_accelerator_top.sv`: `p_axi_in_stable`, `p_axi_out_stable`
- 5 `cover property` checks (`tb/accelerator_tb.sv`):
  - `cov_axi_valid`, `cov_axi_ready`, `cov_axi_last`, `cov_axi_transfer`, `cov_axi_stall`
