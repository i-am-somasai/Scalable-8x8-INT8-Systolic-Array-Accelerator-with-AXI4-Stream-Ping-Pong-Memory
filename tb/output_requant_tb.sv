`timescale 1ns / 1ps

module output_requant_tb;
    localparam int ARRAY_COLS = 8;
    localparam int ACC_WIDTH  = 32;
    localparam int OUT_WIDTH  = 8;

    logic [ARRAY_COLS*ACC_WIDTH-1:0] data_in;
    logic [ARRAY_COLS*ACC_WIDTH-1:0] out_bypass;
    logic [ARRAY_COLS*OUT_WIDTH-1:0] out_s0;
    logic [ARRAY_COLS*OUT_WIDTH-1:0] out_s1;
    logic [ARRAY_COLS*OUT_WIDTH-1:0] out_s4;
    logic [ARRAY_COLS*OUT_WIDTH-1:0] out_s4_relu;

    int errors = 0;

    output_requant #(
        .ARRAY_COLS(ARRAY_COLS), .ACC_WIDTH(ACC_WIDTH), .OUT_WIDTH(OUT_WIDTH),
        .REQUANT_EN(0), .REQUANT_SHIFT(0), .RELU_EN(0)
    ) dut_bypass (
        .data_in(data_in),
        .data_out(out_bypass)
    );

    output_requant #(
        .ARRAY_COLS(ARRAY_COLS), .ACC_WIDTH(ACC_WIDTH), .OUT_WIDTH(OUT_WIDTH),
        .REQUANT_EN(1), .REQUANT_SHIFT(0), .RELU_EN(0)
    ) dut_s0 (
        .data_in(data_in),
        .data_out(out_s0)
    );

    output_requant #(
        .ARRAY_COLS(ARRAY_COLS), .ACC_WIDTH(ACC_WIDTH), .OUT_WIDTH(OUT_WIDTH),
        .REQUANT_EN(1), .REQUANT_SHIFT(1), .RELU_EN(0)
    ) dut_s1 (
        .data_in(data_in),
        .data_out(out_s1)
    );

    output_requant #(
        .ARRAY_COLS(ARRAY_COLS), .ACC_WIDTH(ACC_WIDTH), .OUT_WIDTH(OUT_WIDTH),
        .REQUANT_EN(1), .REQUANT_SHIFT(4), .RELU_EN(0)
    ) dut_s4 (
        .data_in(data_in),
        .data_out(out_s4)
    );

    output_requant #(
        .ARRAY_COLS(ARRAY_COLS), .ACC_WIDTH(ACC_WIDTH), .OUT_WIDTH(OUT_WIDTH),
        .REQUANT_EN(1), .REQUANT_SHIFT(4), .RELU_EN(1)
    ) dut_s4_relu (
        .data_in(data_in),
        .data_out(out_s4_relu)
    );

    task automatic set_lane(input int idx, input logic signed [ACC_WIDTH-1:0] val);
        data_in[idx*ACC_WIDTH +: ACC_WIDTH] = val;
    endtask

    task automatic check_lane_s8(
        input string tag,
        input int idx,
        input logic signed [OUT_WIDTH-1:0] got,
        input logic signed [OUT_WIDTH-1:0] exp
    );
        if (got !== exp) begin
            $display("  [FAILED] %s lane %0d: got %0d, expected %0d", tag, idx, got, exp);
            errors++;
        end
    endtask

    initial begin
        $display("=================================================");
        $display("          OUTPUT REQUANT UNIT TESTBENCH          ");
        $display("=================================================");

        // Case 1: Bypass + exact/saturation bounds at shift=0
        set_lane(0,  32'sd0);
        set_lane(1,  32'sd127);
        set_lane(2, -32'sd128);
        set_lane(3,  32'sd128);
        set_lane(4, -32'sd129);
        set_lane(5,  32'sh7FFFFFFF); // INT32_MAX
        set_lane(6,  32'sh80000000); // INT32_MIN
        set_lane(7, -32'sd42);
        #1;

        if (out_bypass !== data_in) begin
            $display("  [FAILED] bypass mode altered data_in");
            errors++;
        end else begin
            $display("[PASSED] REQUANT_EN=0 bypass");
        end

        check_lane_s8("s0", 0, $signed(out_s0[0*8 +: 8]),  8'sd0);
        check_lane_s8("s0", 1, $signed(out_s0[1*8 +: 8]),  8'sd127);
        check_lane_s8("s0", 2, $signed(out_s0[2*8 +: 8]), -8'sd128);
        check_lane_s8("s0", 3, $signed(out_s0[3*8 +: 8]),  8'sd127);
        check_lane_s8("s0", 4, $signed(out_s0[4*8 +: 8]), -8'sd128);
        check_lane_s8("s0", 5, $signed(out_s0[5*8 +: 8]),  8'sd127);
        check_lane_s8("s0", 6, $signed(out_s0[6*8 +: 8]), -8'sd128);
        check_lane_s8("s0", 7, $signed(out_s0[7*8 +: 8]), -8'sd42);
        if (errors == 0) $display("[PASSED] shift=0 exact bounds and saturation");

        // Case 2: shift=1 rounding ties, exact -128/127, and INT32_MAX no-wrap
        set_lane(0,  32'sd1);          // (1+1)>>1 = 1
        set_lane(1, -32'sd1);          // (-1+1)>>1 = 0
        set_lane(2, -32'sd3);          // (-3+1)>>1 = -1
        set_lane(3,  32'sd254);        // (254+1)>>1 = 127
        set_lane(4,  32'sd255);        // (255+1)>>1 = 128 -> sat 127
        set_lane(5, -32'sd256);        // (-256+1)>>1 = -128
        set_lane(6, -32'sd258);        // (-258+1)>>1 = -129 -> sat -128
        set_lane(7,  32'sh7FFFFFFF);   // INT32_MAX must saturate +127, not wrap
        #1;

        check_lane_s8("s1", 0, $signed(out_s1[0*8 +: 8]),  8'sd1);
        check_lane_s8("s1", 1, $signed(out_s1[1*8 +: 8]),  8'sd0);
        check_lane_s8("s1", 2, $signed(out_s1[2*8 +: 8]), -8'sd1);
        check_lane_s8("s1", 3, $signed(out_s1[3*8 +: 8]),  8'sd127);
        check_lane_s8("s1", 4, $signed(out_s1[4*8 +: 8]),  8'sd127);
        check_lane_s8("s1", 5, $signed(out_s1[5*8 +: 8]), -8'sd128);
        check_lane_s8("s1", 6, $signed(out_s1[6*8 +: 8]), -8'sd128);
        check_lane_s8("s1", 7, $signed(out_s1[7*8 +: 8]),  8'sd127);
        if (errors == 0) $display("[PASSED] shift=1 rounding ties, boundaries, INT32_MAX");

        // Case 3: shift=4 with and without ReLU
        set_lane(0,  32'sd7);          // (7+8)>>4 = 0
        set_lane(1,  32'sd8);          // (8+8)>>4 = 1
        set_lane(2, -32'sd8);          // (-8+8)>>4 = 0
        set_lane(3, -32'sd9);          // (-9+8)>>4 = -1 (ReLU -> 0)
        set_lane(4,  32'sd2032);       // (2032+8)>>4 = 127
        set_lane(5,  32'sd2040);       // (2040+8)>>4 = 128 -> sat 127
        set_lane(6, -32'sd2048);       // (-2048+8)>>4 = -128 (ReLU -> 0)
        set_lane(7, -32'sd2057);       // (-2057+8)>>4 = -129 -> sat -128 (ReLU -> 0)
        #1;

        check_lane_s8("s4", 0, $signed(out_s4[0*8 +: 8]),  8'sd0);
        check_lane_s8("s4", 1, $signed(out_s4[1*8 +: 8]),  8'sd1);
        check_lane_s8("s4", 2, $signed(out_s4[2*8 +: 8]),  8'sd0);
        check_lane_s8("s4", 3, $signed(out_s4[3*8 +: 8]), -8'sd1);
        check_lane_s8("s4", 4, $signed(out_s4[4*8 +: 8]),  8'sd127);
        check_lane_s8("s4", 5, $signed(out_s4[5*8 +: 8]),  8'sd127);
        check_lane_s8("s4", 6, $signed(out_s4[6*8 +: 8]), -8'sd128);
        check_lane_s8("s4", 7, $signed(out_s4[7*8 +: 8]), -8'sd128);

        check_lane_s8("s4_relu", 0, $signed(out_s4_relu[0*8 +: 8]), 8'sd0);
        check_lane_s8("s4_relu", 1, $signed(out_s4_relu[1*8 +: 8]), 8'sd1);
        check_lane_s8("s4_relu", 2, $signed(out_s4_relu[2*8 +: 8]), 8'sd0);
        check_lane_s8("s4_relu", 3, $signed(out_s4_relu[3*8 +: 8]), 8'sd0);
        check_lane_s8("s4_relu", 4, $signed(out_s4_relu[4*8 +: 8]), 8'sd127);
        check_lane_s8("s4_relu", 5, $signed(out_s4_relu[5*8 +: 8]), 8'sd127);
        check_lane_s8("s4_relu", 6, $signed(out_s4_relu[6*8 +: 8]), 8'sd0);
        check_lane_s8("s4_relu", 7, $signed(out_s4_relu[7*8 +: 8]), 8'sd0);

        if (errors == 0) begin
            $display("[PASSED] shift=4 with and without ReLU");
            $display("=================================================");
            $display("          OUTPUT REQUANT TB PASSED               ");
            $display("=================================================");
        end else begin
            $display("=================================================");
            $display("          OUTPUT REQUANT TB FAILED (%0d errors)  ", errors);
            $display("=================================================");
            $fatal(1, "output_requant_tb failed");
        end
        $finish;
    end
endmodule
