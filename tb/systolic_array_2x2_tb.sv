`timescale 1ns / 1ps

module systolic_array_2x2_tb;

    localparam int DATA_WIDTH = 8;
    localparam int ACC_WIDTH  = 32;
    localparam time CLK_PERIOD = 10ns;

    logic                          clk;
    logic                          rst;
    logic                          en;
    logic                          clear;
    logic                          drain;

    logic signed [DATA_WIDTH-1:0]  a_in [1:0];
    logic signed [DATA_WIDTH-1:0]  b_in [1:0];
    wire signed [ACC_WIDTH-1:0]    acc_out [1:0];

    int errors = 0;

    systolic_array_2x2 #(
        .DATA_WIDTH(DATA_WIDTH),
        .ACC_WIDTH(ACC_WIDTH)
    ) dut (
        .clk(clk),
        .rst(rst),
        .en(en),
        .clear(clear),
        .drain(drain),
        .a_in(a_in),
        .b_in(b_in),
        .acc_out(acc_out)
    );

    initial begin
        clk = 0;
        forever #(CLK_PERIOD/2) clk = ~clk;
    end

    initial begin
        rst = 1;
        en = 0;
        clear = 0;
        drain = 0;
        a_in[0] = '0; a_in[1] = '0;
        b_in[0] = '0; b_in[1] = '0;

        repeat (2) @(posedge clk);
        @(negedge clk);
        rst = 0;

        $display("=================================================");
        $display("          2x2 SYSTOLIC ARRAY TESTBENCH           ");
        $display("=================================================");

        // Clear accumulators before starting
        @(negedge clk);
        clear = 1;
        @(posedge clk);
        @(negedge clk);
        clear = 0;
        en = 1;

        // Cycle 0: A(0,0)=1, B(0,0)=5
        a_in[0] = 8'sd1; a_in[1] = 8'sd0;
        b_in[0] = 8'sd5; b_in[1] = 8'sd0;
        @(posedge clk);

        // Cycle 1: A(0,1)=2, A(1,0)=3, B(1,0)=7, B(0,1)=6
        @(negedge clk);
        a_in[0] = 8'sd2; a_in[1] = 8'sd3;
        b_in[0] = 8'sd7; b_in[1] = 8'sd6;
        @(posedge clk);

        // Cycle 2: A(1,1)=4, B(1,1)=8
        @(negedge clk);
        a_in[0] = 8'sd0; a_in[1] = 8'sd4;
        b_in[0] = 8'sd0; b_in[1] = 8'sd8;
        @(posedge clk);

        // Cycle 3: Flush zeros so PE(1,1) completes final MAC
        @(negedge clk);
        a_in[0] = 8'sd0; a_in[1] = 8'sd0;
        b_in[0] = 8'sd0; b_in[1] = 8'sd0;
        @(posedge clk);

        @(negedge clk);
        en = 0;

        // Drain Phase: Row 1 is already at bottom boundary acc_out before first drain clock edge
        drain = 1;
        #1;
        $display("[Drain 1] acc_out[0] = %0d (Expected 43), acc_out[1] = %0d (Expected 50)", acc_out[0], acc_out[1]);
        if (acc_out[0] !== 32'sd43 || acc_out[1] !== 32'sd50) begin
            $display("  -> FAILED: Drain 1 mismatch.");
            errors++;
        end else begin
            $display("  -> PASSED: Row 1 of C is correct.");
        end

        // First drain clock shifts Row 0 into bottom row
        @(posedge clk);
        #1;
        $display("[Drain 2] acc_out[0] = %0d (Expected 19), acc_out[1] = %0d (Expected 22)", acc_out[0], acc_out[1]);
        if (acc_out[0] !== 32'sd19 || acc_out[1] !== 32'sd22) begin
            $display("  -> FAILED: Drain 2 mismatch.");
            errors++;
        end else begin
            $display("  -> PASSED: Row 0 of C is correct.");
        end

        @(negedge clk);
        drain = 0;

        $display("=================================================");
        if (errors == 0) begin
            $display("          2x2 SYSTOLIC ARRAY PASSED              ");
        end else begin
            $display("          2x2 SYSTOLIC ARRAY FAILED (%0d)        ", errors);
            $fatal(1, "systolic_array_2x2_tb failed");
        end
        $display("=================================================");
        $finish;
    end

endmodule
