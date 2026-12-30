# Hardware architecture

The accelerator splits bus interfacing, double-buffered tile storage, control, input skewing, and the MAC grid into separate SystemVerilog modules.

## System block diagram

```text
    External source (AXI4-Stream, 64-bit at 8x8)
             |
             v
    +-------------------------+
    |   axi_stream_input.sv   |   Input FSM (no skid buffer)
    +------------+------------+
                 | wr_en_a/b, wr_addr_a/b, load_done, load_is_last
                 v
    +-------------------------+   +-------------------------+
    |  ping_pong_buffer (A)   |   |  ping_pong_buffer (B)   |  2 banks each
    +------------+------------+   +------------+------------+
                 |                             |
                 +--------------+--------------+
                                | rd_data_a, rd_data_b
                                v
    +-------------------------------------------------------+
    |               accelerator_controller.sv               |  FSM: IDLE, INIT, COMPUTE, DRAIN
    +---------------------------+---------------------------+
                                | array_en, array_clear, array_drain
                                v
    +-------------------------------------------------------+
    |               array_feeder.sv (A and B)               |  Triangular delay (0..N-1 cycles)
    +---------------------------+---------------------------+
                                | skewed_a_flat, skewed_b_flat
                                v
    +-------------------------------------------------------+
    |                  systolic_array.sv                    |  NxN grid of systolic_pe
    |   Output-stationary INT8 MAC, INT32 vertical drain    |
    +---------------------------+---------------------------+
                                | flat_acc_out (256-bit at 8x8)
                                v
    +-------------------------+
    |  axi_stream_output.sv   |   2-entry skid buffer
    +------------+------------+
                 |
                 v
    External sink (AXI4-Stream, 256-bit at 8x8)
```

### Datapath with optional `output_requant`

```mermaid
flowchart LR
    IN["s_axis (64b INT8)"] --> AI["axi_stream_input"]
    AI --> PP["ping_pong_buffer A/B"]
    PP --> AF["array_feeder A/B (skew)"]
    AF --> SA["systolic_array (8x8 INT8->INT32)"]
    SA --> RQ["output_requant (REQUANT_EN=0 bypass / 1 shift+ReLU+sat)"]
    RQ --> AO["axi_stream_output (2-entry skid buf)"]
    AO --> OUT["m_axis (256b INT32 / 64b INT8)"]
```

## Module hierarchy

1. `systolic_accelerator_top.sv`: Structural top-level wrapper exposing only clock, reset, `s_axis_*`, and `m_axis_*` ports. It enforces `ARRAY_ROWS == ARRAY_COLS` at elaboration time and derives `AXIS_DATA_WIDTH` and `M_AXIS_WIDTH` from the array dimensions.
2. `axi_stream_input.sv`: Receives `ARRAY_ROWS` beats of transposed matrix `A` followed by `ARRAY_COLS` beats of matrix `B` per tile using registered FSM handshaking without an input skid buffer.
3. `buffer_controller.sv`: Tracks bank validity (`bank0_valid`, `bank1_valid`), last-tile flags, and separate `load_ptr` and `compute_ptr` pointers so loading tile `k+1` overlaps computing tile `k`.
4. `ping_pong_buffer.sv`: Instantiated once for `A` and once for `B`. Each holds two synchronous-read, synchronous-write memory banks (`bank0` and `bank1`).
5. `accelerator_controller.sv`: Drives `INIT`, `COMPUTE`, and `DRAIN` sequences, delays `array_en` by one cycle to match synchronous memory reads, and stalls `DRAIN` when `internal_ready` is low.
6. `array_feeder.sv`: Instantiated twice (`feeder_a` and `feeder_b`) to delay lane `i` by `i` cycles (`0..N-1`) under `array_en`.
7. `systolic_array.sv`: Builds the parameterized `ARRAY_ROWS x ARRAY_COLS` PE grid (`4x4`, `8x8`, `16x16`, and `21x21` verified in simulation). There is no output de-skew stage because accumulators drain one full row per cycle.
8. `systolic_pe.sv`: Leaf MAC cell holding an 8-bit signed multiplier feeding a 32-bit signed accumulator register (`acc_out`) with synchronous clear and vertical drain shifting.
9. `output_requant.sv`: Optional combinational post-drain scaling stage (`REQUANT_EN = 0` by default for zero added logic). When enabled (`REQUANT_EN = 1`), it applies shift-only round-half-up scaling, optional ReLU (`RELU_EN`), and signed saturation to INT8, narrowing `M_AXIS_WIDTH` to `64` bits at 8x8.
10. `axi_stream_output.sv`: Wraps the drain bus in a 2-entry skid buffer (`data_reg` and `skid_data_reg`) so downstream `m_axis_tready` stalls never drop a drained row.

## Design choices

### Array size (8x8 default)

An 8x8 grid contains 64 PEs and gives 64 MACs/cycle peak compute density while keeping standard-cell area small enough to place and route on SKY130 at 100 MHz (`708,856 um^2` post-route pre-filler standard-cell area at 54% utilization in a roughly `1.36 mm^2` die). Larger arrays increase peak throughput per tile boundary at the cost of routing area and lower utilization on matrices smaller than the array width; parameters allow scaling cleanly across verified square sizes (`4x4`, `8x8`, `16x16`, `21x21`).

### Arithmetic format (signed INT8 to INT32)

Signed 8-bit operands cut multiplier hardware cost compared with 16-bit integer or floating-point units. Each `INT8 x INT8` product fits in 16 signed bits and accumulates into a 32-bit signed register, avoiding intermediate overflow across multi-K tiles up to 131,071 consecutive worst-case `(-128)*(-128)` products. Outputs leave the array as raw 32-bit signed integers by default (`REQUANT_EN = 0`); enabling `output_requant` (`REQUANT_EN = 1`) scales, optionally applies ReLU, and saturates outputs to signed INT8 (`64` bits wide at 8x8).

### Output-stationary dataflow

Keeping partial sums inside each PE means intermediate partial results stay on chip across arbitrarily many K-tiles without streaming partial matrices back and forth over the AXI bus. Because every column drains row-by-row on the bottom edge during `DRAIN`, no inverse output de-skew buffer is needed. Matrix multiplication maps directly; 2D convolutions require software `im2col` lowering.

### Double buffering and AXI framing

Splitting each input tile memory into two banks doubles local buffer storage (`ping_pong_buffer`) so the input AXI channel can load tile `k+1` while the compute FSM reads tile `k`. On the output side, `axi_stream_output` absorbs downstream `m_axis_tready` deassertions with two register stages (`data_reg` and `skid_data_reg`) so the array drain FSM pauses cleanly between rows. On the input side, `axi_stream_input` applies `s_axis_tready` backpressure directly from its FSM rather than adding a third set of wide buffer registers.
