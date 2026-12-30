# Systolic dataflow and multi-K tiling

The array implements an output-stationary matrix multiply `C = A x B` on signed INT8 operands with signed INT32 accumulation.

## Data movement inside the grid

In an output-stationary PE grid, partial sums stay inside each PE while operands flow orthogonally across rows and columns:

- Matrix `A` enters on the left boundary and steps horizontally from left to right.
- Matrix `B` enters on the top boundary and steps vertically from top to bottom.
- Each PE computes `acc_out <= acc_out + (a_in * b_in)` when `en` is high.

```text
          B_in[0]  B_in[1]       B_in[7]
            |        |             |
A_in[0] -- PE(0,0)- PE(0,1)- ... - PE(0,7)
            |        |             |
A_in[1] -- PE(1,0)- PE(1,1)- ... - PE(1,7)
            |        |             |
           ...      ...           ...
            |        |             |
A_in[7] -- PE(7,0)- PE(7,1)- ... - PE(7,7)
            |        |             |
          Out[0]   Out[1]        Out[7]
```

At 8x8, all 64 PEs compute one MAC per active cycle, giving a peak rate of 64 MACs/cycle (6.4 GMACs/s at 100 MHz). Average throughput approaches this peak as `K` grows and amortizes the skew flush and 8-cycle drain overhead.

## Arithmetic and sign extension

For each matrix element:

$$C_{i,j} = \sum_{k=0}^{K-1} (A_{i,k} \times B_{k,j})$$

- Inputs are 8-bit signed integers (`[-128, 127]`).
- Products require 16 signed bits (`-128 * -128 = 16,384`).
- `systolic_pe` sign-extends the 16-bit product to 32 bits (`ACC_WIDTH'(product)`) before adding it into `acc_out`.
- Results drain as raw 32-bit signed integers without quantization, saturation, or activation logic.

For example, with `K = 3` at `PE(0,0)`:
- Cycle 1: `A = 5, B = 10` -> product `50`, `acc_out = 50`
- Cycle 2: `A = -2, B = 4` -> product `-8`, `acc_out = 42`
- Cycle 3: `A = 3, B = -1` -> product `-3`, `acc_out = 39`

## Wavefront skew, compute, and drain

To align dot-product terms at every PE without an output de-skew network:

1. Input skew (`array_feeder.sv`): Lane `i` is delayed by `i` cycles (`0` for lane 0, `ARRAY_DIM - 1` for the last lane). Row `0` / column `0` meet at `PE(0,0)` first, and the wavefront reaches `PE(N-1,N-1)` after `2*(N-1)` cycles (`14` cycles at 8x8).
2. Compute window (`accelerator_controller.sv`): `rd_en` and `rd_phase` stay high for `ARRAY_DIM` cycles (`8` at 8x8) to read one tile from memory. After that, `top` masks `flat_a_in` and `flat_b_in` to zero while `array_en` stays high until `t_cnt == 3*ARRAY_DIM + 1` (`25` at 8x8) so trailing lanes finish shifting through the skew buffers and PE array.
3. Drain (`DRAIN` state): `array_drain` configures each PE column as a vertical shift register (`acc_out <= acc_in` with top row receiving `0`). Row `N-1` exits first on `flat_acc_out`, followed upward to row `0`, taking `ARRAY_DIM` cycles (`8` at 8x8) with no de-skew registers required. Downstream stalls deassert `internal_ready` and freeze both `array_drain` and the controller counter.

## Worked 2x2 example

`tb/systolic_array_2x2_tb.sv` multiplies `A = [[1, 2], [3, 4]]` by `B = [[5, 6], [7, 8]]` (expected `C = [[19, 22], [43, 50]]`):

| Cycle | Inputs (`a_in[0], a_in[1]`; `b_in[0], b_in[1]`) | `PE(0,0)` | `PE(0,1)` | `PE(1,0)` | `PE(1,1)` |
|---:|---|---|---|---|---|
| 0 | `1, 0`; `5, 0` | `0 + 1*5 = 5` | `0` | `0` | `0` |
| 1 | `2, 3`; `7, 6` | `5 + 2*7 = 19` | `0 + 1*6 = 6` | `0 + 3*5 = 15` | `0` |
| 2 | `0, 4`; `0, 8` | `19` | `6 + 2*8 = 22` | `15 + 4*7 = 43` | `0 + 3*6 = 18` |
| 3 | `0, 0`; `0, 0` (flush) | `19` | `22` | `43` | `18 + 4*8 = 50` |

Drain outputs bottom-row first:
- **Drain 1 (before first drain clock):** `acc_out[0] = 43`, `acc_out[1] = 50` (Row 1 of `C`).
- **Drain 2 (after first drain clock):** `acc_out[0] = 19`, `acc_out[1] = 22` (Row 0 of `C`).

At 8x8 the same wavefront spans `ARRAY_DIM = 8`: lane `i` is skewed by `i` cycles in `array_feeder`, memory reads run for `8` cycles, `array_en` holds through `t_cnt == 25` (`3*8 + 1`) to flush `PE(7,7)`, and `DRAIN` shifts rows `7` down to `0` across `8` active output cycles.

## Multi-K tiling

Matrices larger in `K` than `ARRAY_DIM` (such as `8x32` times `32x8`) are split into `K` sequential tiles of `ARRAY_DIM x ARRAY_DIM` elements:

1. On the first tile (`is_first_tile = 1`), the controller passes through `INIT`, pulsing `array_clear` for one cycle to zero all accumulators.
2. Each non-final tile ends `COMPUTE` with `compute_done = 1`, `is_first_tile` cleared to `0`, and returns to `IDLE` without clearing accumulators.
3. The next K-tile skips `INIT` and adds its partial products directly into the existing PE accumulators.
4. When `s_axis_tlast` is asserted on the final beat of matrix `B`, `compute_is_last` propagates through `buffer_controller`. At the end of that tile's `COMPUTE` window, the controller enters `DRAIN`, streams `C` out, asserts `internal_last` on row 0, and sets `is_first_tile` back to `1` for the next matrix pair.
