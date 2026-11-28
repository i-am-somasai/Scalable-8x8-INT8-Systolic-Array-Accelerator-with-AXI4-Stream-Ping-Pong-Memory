# Ping-pong buffering

To overlap AXI tile transfers with systolic computation, matrix `A` and matrix `B` each have a dedicated dual-bank memory (`ping_pong_buffer.sv`) managed by `buffer_controller.sv`.

## Memory layout

Each `ping_pong_buffer` instance holds two synchronous arrays (`bank0` and `bank1`), parameterized by `WORD_WIDTH` (`64` bits at 8x8) and `DEPTH` (`8` entries at 8x8):

- Load bank (`load_bank_sel`): Written by `axi_stream_input` via `wr_en`, `wr_addr`, and `wr_data`.
- Compute bank (`compute_bank_sel`): Read synchronously by `accelerator_controller` via `rd_en`, `rd_addr`, and `rd_data`.

Reads are registered on `posedge clk` (1-cycle latency). `systolic_accelerator_top` delays `rd_phase` by one cycle into `rd_phase_q` so zero-padding aligns with valid SRAM read data.

## Load and compute overlap

```text
Time -------->
AXI input  : [Load Tile 0 -> Bank 0] [Load Tile 1 -> Bank 1] [Load Tile 2 -> Bank 0] ...
Compute FSM: [    IDLE (Waiting)   ] [Compute Tile 0 (Bank 0)] [Compute Tile 1 (Bank 1)] ...
```

While the array processes tile 0 from `bank0`, `axi_stream_input` fills `bank1` with tile 1. Because `load_ptr` and `compute_ptr` increment independently when their own handshake finishes, one bank can lag or lead without overwriting valid data.

## Bank pointers and handshaking

`buffer_controller` maintains separate 1-bit bank valid bits (`bank0_valid`, `bank1_valid`), last-tile bits (`bank0_is_last`, `bank1_is_last`), and bank pointers (`load_ptr`, `compute_ptr`):

- `load_bank_sel = load_ptr` and `compute_bank_sel = compute_ptr`.
- `load_ready` is high when the bank selected by `load_ptr` has `valid == 0` (empty).
- `compute_ready` is high when the bank selected by `compute_ptr` has `valid == 1` (loaded).
- `compute_is_last` reflects `bank0_is_last` or `bank1_is_last` for the current `compute_ptr`.

Bank transitions follow two independent events:

1. Load completion (`load_done && load_ready`): Marks the bank at `load_ptr` valid, stores `load_is_last`, and toggles `load_ptr`.
2. Compute completion (`compute_done && compute_ready`): Clears valid on the bank at `compute_ptr` and toggles `compute_ptr`.

If the AXI source stalls, `compute_ready` stays low and the compute FSM waits in `IDLE`. If the array is busy when the next tile arrives, `load_ready` drops low and `axi_stream_input` holds `s_axis_tready` low until the compute bank frees up.
