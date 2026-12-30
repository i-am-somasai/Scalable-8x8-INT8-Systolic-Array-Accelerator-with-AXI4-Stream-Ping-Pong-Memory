# AXI4-Stream interface

External transfers use two AMBA AXI4-Stream ports on `systolic_accelerator_top`:

- Slave input (`s_axis_*`): `AXIS_DATA_WIDTH` bits wide (`ARRAY_ROWS * DATA_WIDTH`, 64 bits at default 8x8), no skid buffer.
- Master output (`m_axis_*`): `M_AXIS_WIDTH` bits wide (`ARRAY_COLS * ACC_WIDTH` = `256` bits by default at 8x8, or `ARRAY_COLS * DATA_WIDTH` = `64` bits when `REQUANT_EN = 1`), buffered by a 2-entry skid buffer.

## Handshaking and protocol rules

Transfers occur when both `TVALID` and `TREADY` are high on `posedge clk`:

```text
clk      : __/‾\__/‾\__/‾\__/‾\__/‾\__
TVALID   : ___/‾‾‾‾‾‾‾\___________/‾‾‾
TREADY   : ___________/‾‾‾‾‾‾‾\___/‾‾‾
Transfer :                       ^ Yes
```

Once `TVALID` goes high, `TDATA` and `TLAST` must remain stable until `TREADY` samples the beat. Concurrent SVA checks (`assert property`) in `axi_stream_input.sv`, `axi_stream_output.sv`, and `systolic_accelerator_top.sv` verify this rule under Verilator.

```mermaid
sequenceDiagram
    participant Host as External Master/Sink
    participant In as axi_stream_input
    participant Core as Buffers + Array
    participant Out as axi_stream_output
    Host->>In: s_axis_tdata (A cols, 8 beats, tlast=0)
    In-->>Host: s_axis_tready=1
    Host->>In: s_axis_tdata (B rows, 8 beats, tlast=1 on last)
    In->>Core: load_done=1, load_is_last=1
    Core->>Core: INIT -> COMPUTE (26 cycles) -> DRAIN
    Core->>Out: internal_valid=1 (row N-1 .. row 0)
    Out->>Host: m_axis_tvalid=1, m_axis_tdata (tlast=1 on row 0)
    Host-->>Out: m_axis_tready=1 (stalls buffered by skid regs)
```

## Input interface (`axi_stream_input.sv`)

`axi_stream_input` uses a three-state FSM (`IDLE`, `LOAD_A`, `LOAD_B`) with no input skid buffer:

1. In `IDLE`, it waits for `load_ready` from `buffer_controller` before asserting `s_axis_tready` in `LOAD_A`.
2. In `LOAD_A`, it writes `ARRAY_ROWS` beats into buffer `A` (`wr_en_a`, `wr_addr_a`).
3. In `LOAD_B`, it writes `ARRAY_COLS` beats into buffer `B` (`wr_en_b`, `wr_addr_b`).
4. On the final beat of `B`, it pulses `load_done` and forwards `s_axis_tlast` as `load_is_last`.

Because `s_axis_tready` is driven from the registered FSM state (`state == LOAD_A || state == LOAD_B`), there is no combinational path from `s_axis_tvalid` to `s_axis_tready`. Backpressure stalls between tiles drop `s_axis_tready` when `IDLE` waits for an empty ping-pong bank.

### Data packing and `TLAST` framing

At 8x8, each 64-bit `s_axis_tdata` beat carries 8 signed INT8 elements, with element `i` in `s_axis_tdata[8*i +: 8]`.

- Matrix `A` must be pre-transposed in memory so beat `k` delivers column `k` of `A` (`A[0..7][k]`).
- Matrix `B` streams row-by-row so beat `k` delivers row `k` of `B` (`B[k][0..7]`).
- For multi-K matrix multiplication, keep `s_axis_tlast` low on intermediate K-tiles and assert `s_axis_tlast = 1` on the final beat (`ARRAY_COLS - 1`) of matrix `B` in the last K-tile.

## Output interface (`axi_stream_output.sv`)

When `DRAIN` runs, the systolic array shifts out one `M_AXIS_WIDTH`-bit row per active cycle. Because the shift chain spans the full PE column grid, external `m_axis_tready` backpressure cannot stop combinational shifts mid-cycle without buffering.

`axi_stream_output` solves this with two register stages (`data_reg`/`valid_reg`/`last_reg` and `skid_data_reg`/`skid_last_reg`/`skid_valid_reg`):

- `internal_ready` is `!skid_valid_reg`.
- When `m_axis_tready` is low while `valid_reg` is high and `internal_valid && internal_ready` is asserted, the arriving row is captured into `skid_data_reg`, setting `skid_valid_reg <= 1` and dropping `internal_ready` on the next cycle so the drain FSM pauses cleanly.
- Once `m_axis_tready` returns high, `skid_data_reg` drains into `data_reg` before `internal_ready` reasserts, losing no rows and breaking any combinational path between `m_axis_tready` and `m_axis_tvalid`.
- By default (`REQUANT_EN = 0`), each 256-bit `m_axis_tdata` word holds 8 INT32 elements (`m_axis_tdata[32*c +: 32]`), emitted in bottom-row-first drain order (`C[N-1]` down to `C[0]`), with `m_axis_tlast` set on row `0`. When `REQUANT_EN = 1`, each 64-bit word holds 8 signed INT8 elements (`m_axis_tdata[8*c +: 8]`).
