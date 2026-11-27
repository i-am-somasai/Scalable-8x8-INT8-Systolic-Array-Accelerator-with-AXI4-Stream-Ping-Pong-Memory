`timescale 1ns / 1ps

module pe_tb;

    localparam int DATA_WIDTH = 8;
    localparam int ACC_WIDTH  = 32;
    localparam time CLK_PERIOD = 10ns;

    logic                          clk;
    logic                          rst;
    logic                          en;
    logic                          clear;
    logic                          drain;

    logic signed [DATA_WIDTH-1:0]  a_in;
    logic signed [DATA_WIDTH-1:0]  b_in;
    logic signed [ACC_WIDTH-1:0]   acc_in;

    logic signed [DATA_WIDTH-1:0]  a_out;
    logic signed [DATA_WIDTH-1:0]  b_out;
    logic signed [ACC_WIDTH-1:0]   acc_out;

    int errors = 0;

    systolic_pe #(
        .DATA_WIDTH(DATA_WIDTH),
        .ACC_WIDTH(ACC_WIDTH)
    ) dut (.*);

    initial begin
        clk = 0;
        forever #(CLK_PERIOD/2) clk = ~clk;
    end

    task automatic step_and_check(
        input string test_name,
        input logic signed [ACC_WIDTH-1:0] expected_acc,
        input logic signed [DATA_WIDTH-1:0] expected_a_out,
        input logic signed [DATA_WIDTH-1:0] expected_b_out
    );
        begin
            @(posedge clk);
            #1;
            if (acc_out !== expected_acc || a_out !== expected_a_out || b_out !== expected_b_out) begin
                $display("[FAILED] %s", test_name);
                $display("  Expected: acc=%0d, a_out=%0d, b_out=%0d", expected_acc, expected_a_out, expected_b_out);
                $display("  Got     : acc=%0d, a_out=%0d, b_out=%0d", acc_out, a_out, b_out);
                errors++;
            end else begin
                $display("[PASSED] %s", test_name);
            end
        end
    endtask

    initial begin
        rst = 1;
        en = 0;
        clear = 0;
        drain = 0;
        a_in = '0;
        b_in = '0;
        acc_in = '0;

        repeat (2) @(posedge clk);
        @(negedge clk);
        rst = 0;

        $display("=================================================");
        $display("              PE TESTBENCH START                 ");
        $display("=================================================");

        // Test 1: Positive * Positive
        @(negedge clk);
        en = 1; a_in = 8'sd10; b_in = 8'sd5;
        step_and_check("Positive * Positive", 32'sd50, 8'sd10, 8'sd5);

        // Test 2: Accumulate Mixed Signs
        @(negedge clk);
        a_in = -8'sd4; b_in = 8'sd6;
        step_and_check("Accumulate Negative", 32'sd26, -8'sd4, 8'sd6);

        // Test 3: Clear Active
        @(negedge clk);
        clear = 1; a_in = 8'sd12; b_in = 8'sd2;
        step_and_check("Clear Active", 32'sd0, 8'sd12, 8'sd2);

        // Test 4: Post Clear MAC
        @(negedge clk);
        clear = 0;
        step_and_check("Post Clear MAC", 32'sd24, 8'sd12, 8'sd2);

        // Test 5: Max Pos * Max Pos (+127 * +127)
        @(negedge clk); clear = 1; @(posedge clk);
        @(negedge clk); clear = 0; a_in = 8'sd127; b_in = 8'sd127;
        step_and_check("Max Pos * Max Pos (+127 * +127)", 32'sd16129, 8'sd127, 8'sd127);

        // Test 6: Min Neg * Min Neg (-128 * -128)
        @(negedge clk); clear = 1; @(posedge clk);
        @(negedge clk); clear = 0; a_in = -8'sd128; b_in = -8'sd128;
        step_and_check("Min Neg * Min Neg (-128 * -128)", 32'sd16384, -8'sd128, -8'sd128);

        // Test 7: Min Neg * Max Pos (-128 * +127)
        @(negedge clk); clear = 1; @(posedge clk);
        @(negedge clk); clear = 0; a_in = -8'sd128; b_in = 8'sd127;
        step_and_check("Min Neg * Max Pos (-128 * +127)", -32'sd16256, -8'sd128, 8'sd127);

        // Test 8: Zero Multiplication
        @(negedge clk);
        a_in = 8'sd0; b_in = 8'sd55;
        step_and_check("Zero Multiplication", -32'sd16256, 8'sd0, 8'sd55);

        // Test 9: Pipeline Stall (en = 0)
        @(negedge clk);
        en = 0; a_in = 8'sd10; b_in = 8'sd10;
        step_and_check("Pipeline Stall", -32'sd16256, 8'sd0, 8'sd55);

        // Test 10: Drain Mode
        @(negedge clk);
        drain = 1; en = 0; acc_in = 32'sd9999;
        step_and_check("Drain Shift", 32'sd9999, 8'sd10, 8'sd10);

        $display("=================================================");
        if (errors == 0) begin
            $display("              PE TESTBENCH PASSED                ");
        end else begin
            $display("              PE TESTBENCH FAILED (%0d)          ", errors);
            $fatal(1, "pe_tb failed");
        end
        $display("=================================================");
        $finish;
    end

endmodule
