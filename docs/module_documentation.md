# Module documentation and RTL conventions

The design is written in IEEE 1800-2012 SystemVerilog for synthesis and simulation with Icarus Verilog, Verilator, Yosys, and OpenROAD.

## Coding conventions

- Parameters and `generate` loops build all array dimensions and delay chains from `ARRAY_ROWS`, `ARRAY_COLS`, `DATA_WIDTH`, and `ACC_WIDTH`. Square arrays (`ARRAY_ROWS == ARRAY_COLS`) are checked at elaboration time via `$error`, and square instantiations at `4x4`, `8x8`, `16x16`, and `21x21` are verified in simulation.
- Operands and accumulators use explicit `signed` ports and local types (`ACC_WIDTH'(product)`) so multiplier outputs sign-extend cleanly before addition.
- Control FSMs (`accelerator_controller.sv` and `axi_stream_input.sv`) separate registered state/counters (`always_ff`) from next-state/output logic (`always_comb`).
- Flip-flops use synchronous active-high reset (`if (rst)` on `posedge clk`).
- External AXI ports never feed combinational loops: `axi_stream_input` drives `s_axis_tready` from registered FSM states, and `axi_stream_output` registers outgoing beats through a 2-entry skid buffer.

## Top-level interface reference (`systolic_accelerator_top`)

| Parameter | Default | Description |
|---|---:|---|
| `ARRAY_ROWS` | `8` | Number of PE rows (must equal `ARRAY_COLS`) |
| `ARRAY_COLS` | `8` | Number of PE columns (must equal `ARRAY_ROWS`) |
| `DATA_WIDTH` | `8` | Signed input element width (INT8) |
| `ACC_WIDTH` | `32` | Signed accumulator width (INT32) |
| `REQUANT_EN` | `0` | `0` = raw INT32 bypass, `1` = enable `output_requant` |
| `REQUANT_SHIFT` | `0` | Arithmetic right shift for round-half-up scaling |
| `RELU_EN` | `0` | `1` = clamp negative outputs to `0` when `REQUANT_EN=1` |
| `AXIS_DATA_WIDTH` | `ARRAY_ROWS * DATA_WIDTH` | Input stream width (`64` bits at 8x8) |
| `M_AXIS_WIDTH` | `(REQUANT_EN != 0) ? ARRAY_COLS * DATA_WIDTH : ARRAY_COLS * ACC_WIDTH` | Output stream width (`256` default, `64` when enabled) |

| Port | Dir | Width | Meaning |
|---|---|---|---|
| `clk` | `input` | `1` | Rising-edge clock |
| `rst` | `input` | `1` | Synchronous active-high reset |
| `s_axis_tdata` | `input` | `AXIS_DATA_WIDTH` | Packed tile beat (column of `A`, then row of `B`) |
| `s_axis_tvalid` | `input` | `1` | Input beat valid |
| `s_axis_tready` | `output` | `1` | Ready to accept input beat (no input skid buffer) |
| `s_axis_tlast` | `input` | `1` | Asserted on final beat of `B` in the last K-tile |
| `m_axis_tdata` | `output` | `M_AXIS_WIDTH` | Packed row of `C`, bottom-row first (`C[N-1]`..`C[0]`) |
| `m_axis_tvalid` | `output` | `1` | Output beat valid |
| `m_axis_tready` | `input` | `1` | Downstream ready (buffered by 2-entry skid buffer) |
| `m_axis_tlast` | `output` | `1` | Asserted on final drained row (`C[0]`) |

## Module reference

### 1. `systolic_accelerator_top` (`rtl/top/systolic_accelerator_top.sv`)

Structural top-level wrapper connecting `axi_stream_input`, `buffer_controller`, two `ping_pong_buffer` instances, `accelerator_controller`, two `array_feeder` instances, `systolic_array`, `output_requant`, and `axi_stream_output`.

- Parameters: `ARRAY_ROWS` (`8`), `ARRAY_COLS` (`8`), `DATA_WIDTH` (`8`), `ACC_WIDTH` (`32`), `REQUANT_EN` (`0`), `REQUANT_SHIFT` (`0`), `RELU_EN` (`0`), `AXIS_DATA_WIDTH` (`ARRAY_ROWS * DATA_WIDTH`), `M_AXIS_WIDTH` (`(REQUANT_EN != 0) ? ARRAY_COLS * DATA_WIDTH : ARRAY_COLS * ACC_WIDTH`).
- Derived internal parameters: `ADDR_WIDTH = $clog2(ARRAY_ROWS)`. Elaboration fails with `$error` if `ARRAY_ROWS != ARRAY_COLS`.
- Registers `rd_phase` by one cycle (`rd_phase_q`) so zero-masking on `flat_a_in` and `flat_b_in` matches the 1-cycle synchronous read latency of `ping_pong_buffer`.
- Exposes `s_axis_*` and `m_axis_*` ports plus concurrent assertions `p_axi_in_stable` and `p_axi_out_stable` under `` `ifndef __ICARUS__ ``.

### 2. `systolic_pe` (`rtl/pe/systolic_pe.sv`)

Single output-stationary MAC processing element.

- Parameters: `DATA_WIDTH` (`8`), `ACC_WIDTH` (`32`).
- Ports: `clk`, `rst`, `en`, `clear`, `drain`, `a_in`, `b_in`, `acc_in`, `a_out`, `b_out`, `acc_out`.
- Behavior: Computes signed `a_in * b_in` (`2*DATA_WIDTH` bits) and sign-extends to `ACC_WIDTH`. When `clear` is high, resets `acc_out <= 0`. Else when `drain` is high, shifts `acc_out <= acc_in`. Else when `en` is high, accumulates `acc_out <= acc_out + product_ext`. Whenever `en || drain`, forwards `a_out <= a_in` and `b_out <= b_in`.

### 3. `systolic_array` (`rtl/array/systolic_array.sv`) and `systolic_array_2x2` (`rtl/array/systolic_array_2x2.sv`)

`systolic_array` constructs the parameterized `ARRAY_ROWS x ARRAY_COLS` grid of `systolic_pe` instances using flattened wire arrays (`a_wire_flat`, `b_wire_flat`, `acc_wire_flat`), tying the top row `acc_in` to zero and packing the bottom row `acc_out` values onto `flat_acc_out`.

`systolic_array_2x2` is a fixed 2x2 structural variant used alongside `tb/systolic_array_2x2_tb.sv` to check direct PE interconnect and drain shifting at small scale.

### 4. `array_feeder` (`rtl/control/array_feeder.sv`)

Triangular shift-register network placed between each ping-pong read bus and the systolic array edges.

- Parameters: `ARRAY_DIM` (`8`), `DATA_WIDTH` (`8`).
- Lane `0` passes combinational data directly (`0` cycles delay). Lane `i` (`1 <= i < ARRAY_DIM`) passes through `i` shift stages clocked by `clk` under `en`.

### 5. `accelerator_controller` (`rtl/control/accelerator_controller.sv`)

Control FSM governing clear, memory read, compute flush, and drain cycles (`IDLE`, `INIT`, `COMPUTE`, `DRAIN`).

- Parameters: `ARRAY_DIM` (`8`), `ADDR_WIDTH` (`3`). Derived count bound: `COMPUTE_LAST = 3 * ARRAY_DIM + 1` (`25` at 8x8).
- `INIT`: Pulses `array_clear = 1` on the first tile of a matrix multiply (`is_first_tile = 1`).
- `COMPUTE`: Reads memory (`rd_en`, `rd_phase`) for `ARRAY_DIM` cycles (`t_cnt < ARRAY_DIM`), raises `array_en` starting at `t_cnt > 0` to match the 1-cycle memory latency, and holds `array_en` until `t_cnt == COMPUTE_LAST`. Branches to `DRAIN` when `compute_is_last` is high, or returns `compute_done = 1` and `is_first_tile <= 0` for intermediate K-tiles.
- `DRAIN`: Shifts rows out when `internal_ready` is high (`array_drain = 1`, `internal_valid = 1`), asserts `internal_last` and `compute_done` on `t_cnt == ARRAY_DIM - 1`, and resets `is_first_tile <= 1`. Contains assertion `p_array_clear`.

```mermaid
stateDiagram-v2
    [*] --> IDLE
    IDLE --> INIT : compute_ready && is_first_tile
    IDLE --> COMPUTE : compute_ready && !is_first_tile
    INIT --> COMPUTE : array_clear=1
    COMPUTE --> DRAIN : t_cnt == COMPUTE_LAST && compute_is_last
    COMPUTE --> IDLE : t_cnt == COMPUTE_LAST && !compute_is_last (compute_done=1, is_first_tile=0)
    DRAIN --> IDLE : internal_ready && t_cnt == DIM_LAST (internal_last=1, compute_done=1, is_first_tile=1)
```

### 6. `ping_pong_buffer` (`rtl/memory/ping_pong_buffer.sv`)

Dual-bank synchronous storage (`bank0` and `bank1`).

- Parameters: `WORD_WIDTH` (`64`), `DEPTH` (`8`), `ADDR_WIDTH` (`$clog2(DEPTH)`).
- Writes `wr_data` into the bank selected by `load_bank_sel` on `wr_en`. Reads `rd_data` synchronously from `compute_bank_sel` on `rd_en` (driving zeros when `rd_en` is low).

### 7. `buffer_controller` (`rtl/memory/buffer_controller.sv`)

Tracks `bank0_valid`, `bank1_valid`, `bank0_is_last`, `bank1_is_last`, `load_ptr`, and `compute_ptr`. Drives `load_ready` when the target load bank is empty and `compute_ready` when the target compute bank is valid, flipping each pointer independently on `load_done && load_ready` and `compute_done && compute_ready`.

### 8. `axi_stream_input` (`rtl/axi/axi_stream_input.sv`)

Slave AXI4-Stream receiver (`AXIS_DATA_WIDTH`, `ARRAY_ROWS`, `ARRAY_COLS`, `ADDR_WIDTH`) with `IDLE`, `LOAD_A`, and `LOAD_B` states and no input skid buffer. Drives `s_axis_tready = 1` in `LOAD_A` and `LOAD_B`, writes `A` then `B` tiles, asserts `load_done` and captures `s_axis_tlast` into `load_is_last` on the final beat of `B`. Contains assertions `p_tdata_stable` and `p_tlast_stable`.

```mermaid
stateDiagram-v2
    [*] --> IDLE
    IDLE --> LOAD_A : load_ready
    LOAD_A --> LOAD_B : s_axis_tvalid && s_axis_tready && beat_cnt == LAST_A_BEAT
    LOAD_B --> IDLE : s_axis_tvalid && s_axis_tready && beat_cnt == LAST_B_BEAT (load_done=1)
```

### 9. `output_requant` (`rtl/axi/output_requant.sv`)

Optional combinational post-drain requantization stage placed between `systolic_array` and `axi_stream_output`.

- Parameters: `ARRAY_COLS` (`8`), `ACC_WIDTH` (`32`), `OUT_WIDTH` (`8`), `REQUANT_EN` (`0`), `REQUANT_SHIFT` (`0`), `RELU_EN` (`0`), `OUT_BUS_WIDTH` (`(REQUANT_EN != 0) ? ARRAY_COLS * OUT_WIDTH : ARRAY_COLS * ACC_WIDTH`).
- When `REQUANT_EN == 0` (default), `data_out` passes `data_in` straight through with zero extra logic.
- When `REQUANT_EN != 0`, widens each signed lane by 1 bit, adds `2^(REQUANT_SHIFT-1)` (when `REQUANT_SHIFT > 0`), performs arithmetic right shift by `REQUANT_SHIFT`, applies optional ReLU (`RELU_EN != 0`), and saturates to `[-2^(OUT_WIDTH-1), 2^(OUT_WIDTH-1)-1]`.

### 10. `axi_stream_output` (`rtl/axi/axi_stream_output.sv`)

Master AXI4-Stream transmitter (`M_AXIS_DATA_WIDTH = 256` default) implementing a 2-entry skid buffer (`data_reg` + `skid_data_reg`). Drives `internal_ready = !skid_valid_reg` and holds `m_axis_tdata`/`m_axis_tlast` stable under `m_axis_tready == 0`. Contains assertions `p_tdata_stable` and `p_tlast_stable`.
