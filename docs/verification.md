# Verification Architecture

The verification environment combines standalone unit testbenches (`make test`), a system-level AXI4-Stream testbench (`tb/accelerator_tb.sv`), a Python golden reference model (`python/golden_model.py`, `python/generate_vectors.py`, `python/compare_results.py`), and SystemVerilog Assertions (`assert property`) plus functional `cover property` checks.

## Python Golden Model

`python/golden_model.py` implements `compute_systolic_matmul(A, B)` using NumPy (`np.dot(A.astype(np.int32), B.astype(np.int32))`) when available, with an automatic pure-Python integer fallback when NumPy is not installed.

### Verification Flow
```text
  [generate_vectors.py]
           │
           ├─> verification/test_vectors/A.hex       ─┐
           ├─> verification/test_vectors/B.hex       ─┼─> [accelerator_tb (iverilog / Verilator)]
           ├─> verification/test_vectors/K_tiles.hex ─┘            │
           │                                                       ▼
           └─> verification/test_vectors/C_exp.hex       verification/test_vectors/C_rtl.hex
                        │                                          │
                        └───────────────> [compare_results.py] <───┘
                                                   │
                                                   ▼
                                              PASS / FAIL
```

### Generated Stimulus (`1,008` Transactions, `2,552` K-Tiles)
1. **8 Directed Boundary Cases (`K` in `1..4`):** Random `K=1,2,3,4` checks plus worst-case signed extremes (`+127 * -128`, `-128 * -128`, `+127 * +127`) and zero-matrix checks.
2. **1,000 Randomized Multi-K Transactions:** Uniform random `INT8` inputs across `[-128, 127]` (`randint(-128, 128)` in NumPy / `randint(-128, 127)` in Python) with randomized tile depth `K` in `1..4`.
3. **Hex Formatting:** `A` is transposed into columns, `C_exp` rows are ordered bottom-to-top to match vertical drain order, and `K_tiles.hex` stores hexadecimal tile counts.

---

## RTL Testbenches

- **Unit Testbenches (`make test`):**
  - `tb/pe_tb.sv`: Signed `+`, `-`, boundary INT8 MACs, `clear`, stall (`en=0`), and `drain`.
  - `tb/systolic_array_2x2_tb.sv`: 2×2 skewed wavefront and drain ordering.
  - `tb/systolic_array_tb.sv`: 8×8 parameterized systolic array verification.
  - `tb/ping_pong_tb.sv`: Bank ownership, simultaneous read/write overlap, and `is_last` propagation.
  - `tb/axi_stream_tb.sv`: Input FSM loading (`load_done`/`load_is_last`) and output 2-entry skid buffer stall/flush.
- **System Testbench (`tb/accelerator_tb.sv`):**
  - Dynamically loads all transactions from `K_tiles.hex`.
  - Runs three mid-flight reset recovery tests (**mid-`LOAD_A`**, **mid-`COMPUTE`**, and **mid-`DRAIN`**) and checks that `m_axis_tvalid` remains `0` after reset.
  - Injects randomized `s_axis_tvalid` bubbles, inter-tile delays, and `m_axis_tready` backpressure across all `1,008` transactions.

---

## SystemVerilog Assertions & Functional Coverage

Because Icarus Verilog does not support concurrent SVA `assert property` / `cover property` constructs, those blocks are guarded by `` `ifndef __ICARUS__ `` and execute in Verilator (`--assert --coverage`) or commercial simulators:

- **7 `assert property` checks:**
  - `rtl/axi/axi_stream_input.sv`: `p_tdata_stable`, `p_tlast_stable`
  - `rtl/axi/axi_stream_output.sv`: `p_tdata_stable`, `p_tlast_stable`
  - `rtl/control/accelerator_controller.sv`: `p_array_clear`
  - `rtl/top/systolic_accelerator_top.sv`: `p_axi_in_stable`, `p_axi_out_stable`
- **5 `cover property` checks (`tb/accelerator_tb.sv`):**
  - `cov_axi_valid`, `cov_axi_ready`, `cov_axi_last`, `cov_axi_transfer` (`tvalid && tready`), and `cov_axi_stall` (`tvalid && !tready`).
