`timescale 1ns / 1ps

/**
 * Module: output_requant
 * Description: Optional combinational post-drain requantization stage.
 * Converts signed ACC_WIDTH accumulators to signed OUT_WIDTH activations
 * using arithmetic right shift with round-to-nearest (half up), optional
 * ReLU clamping, and signed saturation to [-2^(OUT_WIDTH-1), 2^(OUT_WIDTH-1)-1].
 *
 * When REQUANT_EN == 0 (default), data passes through unchanged at full
 * ARRAY_COLS * ACC_WIDTH width with zero added logic.
 */
module output_requant #(
    parameter int ARRAY_COLS    = 8,
    parameter int ACC_WIDTH     = 32,
    parameter int OUT_WIDTH     = 8,
    parameter int REQUANT_EN    = 0,
    parameter int REQUANT_SHIFT = 0,
    parameter int RELU_EN       = 0,
    parameter int OUT_BUS_WIDTH = (REQUANT_EN != 0) ? (ARRAY_COLS * OUT_WIDTH) : (ARRAY_COLS * ACC_WIDTH)
)(
    input  logic [ARRAY_COLS*ACC_WIDTH-1:0] data_in,
    output logic [OUT_BUS_WIDTH-1:0]        data_out
);

    localparam signed [ACC_WIDTH:0] SAT_MAX = (ACC_WIDTH+1)'((1 << (OUT_WIDTH - 1)) - 1);
    localparam signed [ACC_WIDTH:0] SAT_MIN = -((ACC_WIDTH+1)'(1 << (OUT_WIDTH - 1)));
    localparam signed [ACC_WIDTH:0] ROUND_BIAS =
        (REQUANT_SHIFT > 0) ? ((ACC_WIDTH+1)'(1) << (REQUANT_SHIFT - 1)) : '0;

    generate
        if (REQUANT_EN == 0) begin : gen_bypass
            assign data_out = data_in;
        end else begin : gen_requant
            if (REQUANT_SHIFT < 0 || REQUANT_SHIFT >= ACC_WIDTH) begin : gen_shift_check
                $error("output_requant requires 0 <= REQUANT_SHIFT < ACC_WIDTH");
            end

            genvar c;
            for (c = 0; c < ARRAY_COLS; c = c + 1) begin : gen_lane
                logic signed [ACC_WIDTH-1:0] lane_in;
                logic signed [ACC_WIDTH:0]   rounded;
                logic signed [ACC_WIDTH:0]   shifted;
                logic signed [OUT_WIDTH-1:0] lane_out;

                assign lane_in = $signed(data_in[c*ACC_WIDTH +: ACC_WIDTH]);
                // Widen by 1 bit before adding rounding bias to avoid INT_MAX wrap.
                assign rounded = {lane_in[ACC_WIDTH-1], lane_in} + ROUND_BIAS;
                assign shifted = rounded >>> REQUANT_SHIFT;

                always_comb begin
                    if (RELU_EN != 0 && shifted < 0) begin
                        lane_out = '0;
                    end else if (shifted > SAT_MAX) begin
                        lane_out = SAT_MAX[OUT_WIDTH-1:0];
                    end else if (shifted < SAT_MIN) begin
                        lane_out = SAT_MIN[OUT_WIDTH-1:0];
                    end else begin
                        lane_out = shifted[OUT_WIDTH-1:0];
                    end
                end

                assign data_out[c*OUT_WIDTH +: OUT_WIDTH] = lane_out;
            end
        end
    endgenerate

endmodule
