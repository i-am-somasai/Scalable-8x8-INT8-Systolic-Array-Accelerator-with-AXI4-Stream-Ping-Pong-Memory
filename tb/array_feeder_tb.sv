`timescale 1ns / 1ps

module array_feeder_tb;

    localparam int ARRAY_DIM  = 8;
    localparam int DATA_WIDTH = 8;
    localparam time CLK_PERIOD = 10ns;

    logic                              clk;
    logic                              rst;
    logic                              en;
    logic [ARRAY_DIM*DATA_WIDTH-1:0]   mem_data_in;
    logic [ARRAY_DIM*DATA_WIDTH-1:0]   skewed_data_out_flat;

    int errors = 0;

    array_feeder #(
        .ARRAY_DIM(ARRAY_DIM),
        .DATA_WIDTH(DATA_WIDTH)
    ) dut (.*);

    initial begin
        clk = 0;
        forever #(CLK_PERIOD/2) clk = ~clk;
    end

    task automatic check_lanes(input int cyc);
        logic [DATA_WIDTH-1:0] got, exp;
        #1;
        for (int i = 0; i < ARRAY_DIM; i++) begin
            got = skewed_data_out_flat[i*DATA_WIDTH +: DATA_WIDTH];
            if (cyc >= i && cyc < (i + ARRAY_DIM))
                exp = 8'((cyc - i + 1) * 10 + i);
            else
                exp = 8'd0;

            if (got !== exp) begin
                $display("[FAILED] Cycle %0d lane %0d: exp=%0d got=%0d", cyc, i, exp, got);
                errors++;
            end
        end
    endtask

    initial begin
        rst = 1;
        en = 0;
        mem_data_in = '0;

        repeat (2) @(posedge clk);
        @(negedge clk);
        rst = 0;

        $display("=================================================");
        $display("           ARRAY FEEDER UNIT TESTBENCH           ");
        $display("=================================================");

        // Drive 8 active beats + 7 flush beats with triangular delay check
        // Note: lane 0 is combinational pass-through, lanes i>0 register on posedge clk
        for (int t = 0; t < (2 * ARRAY_DIM - 1); t++) begin
            @(negedge clk);
            en = 1;
            if (t < ARRAY_DIM) begin
                for (int i = 0; i < ARRAY_DIM; i++)
                    mem_data_in[i*DATA_WIDTH +: DATA_WIDTH] = 8'((t + 1) * 10 + i);
            end else begin
                mem_data_in = '0;
            end
            check_lanes(t);

            // Mid-stream stall check at cycle 4
            if (t == 4) begin
                logic [ARRAY_DIM*DATA_WIDTH-1:0] snapshot;
                snapshot = skewed_data_out_flat;
                en = 0;
                repeat (3) begin
                    @(posedge clk);
                    #1;
                    if (skewed_data_out_flat !== snapshot) begin
                        $display("[FAILED] Stall check: output changed while en=0!");
                        errors++;
                    end
                end
                @(negedge clk);
                en = 1;
            end

            @(posedge clk);
        end

        @(negedge clk);
        en = 0;
        mem_data_in = '0;

        if (errors == 0) begin
            $display("[PASSED] Triangular skew (0..%0d cycles) and stall verified.", ARRAY_DIM - 1);
        end else begin
            $display("[FAILED] array_feeder_tb failed with %0d error(s).", errors);
            $fatal(1, "array_feeder_tb failed");
        end
        $display("=================================================");
        $finish;
    end

endmodule
