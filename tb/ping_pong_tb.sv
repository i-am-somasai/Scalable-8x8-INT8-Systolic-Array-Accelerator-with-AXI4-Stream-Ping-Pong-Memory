`timescale 1ns / 1ps

module ping_pong_tb;

    localparam int WORD_WIDTH = 64;
    localparam int DEPTH = 8;
    localparam int ADDR_WIDTH = 3;
    localparam time CLK_PERIOD = 10ns;

    logic clk;
    logic rst;

    logic load_done;
    logic load_is_last;
    logic load_ready;
    logic compute_done;
    logic compute_ready;
    logic compute_is_last;
    logic compute_bank_sel;
    logic load_bank_sel;

    logic                   wr_en;
    logic [ADDR_WIDTH-1:0]  wr_addr;
    logic [WORD_WIDTH-1:0]  wr_data;

    logic                   rd_en;
    logic [ADDR_WIDTH-1:0]  rd_addr;
    logic [WORD_WIDTH-1:0]  rd_data;

    int errors = 0;

    buffer_controller ctrl_inst (
        .clk(clk),
        .rst(rst),
        .load_done(load_done),
        .load_is_last(load_is_last),
        .load_ready(load_ready),
        .compute_done(compute_done),
        .compute_ready(compute_ready),
        .compute_is_last(compute_is_last),
        .compute_bank_sel(compute_bank_sel),
        .load_bank_sel(load_bank_sel)
    );

    ping_pong_buffer #(
        .WORD_WIDTH(WORD_WIDTH),
        .DEPTH(DEPTH),
        .ADDR_WIDTH(ADDR_WIDTH)
    ) buf_inst (
        .clk(clk),
        .rst(rst),
        .compute_bank_sel(compute_bank_sel),
        .load_bank_sel(load_bank_sel),
        .wr_en(wr_en),
        .wr_addr(wr_addr),
        .wr_data(wr_data),
        .rd_en(rd_en),
        .rd_addr(rd_addr),
        .rd_data(rd_data)
    );

    initial begin
        clk = 0;
        forever #(CLK_PERIOD/2) clk = ~clk;
    end

    initial begin
        rst = 1;
        load_done = 0;
        load_is_last = 0;
        compute_done = 0;
        wr_en = 0;
        wr_addr = '0;
        wr_data = '0;
        rd_en = 0;
        rd_addr = '0;

        repeat (2) @(posedge clk);
        @(negedge clk);
        rst = 0;

        $display("=================================================");
        $display("          PING PONG MEMORY TESTBENCH             ");
        $display("=================================================");

        if (!load_ready) begin
            $display("[FAILED] Should be load ready after reset.");
            errors++;
        end
        if (compute_ready) begin
            $display("[FAILED] Should not be compute ready after reset.");
            errors++;
        end

        // Step 1: Load Bank 0 (is_last = 0)
        $display("[INFO] Loading Bank 0...");
        for (int i = 0; i < DEPTH; i++) begin
            @(negedge clk);
            wr_en = 1;
            wr_addr = i[ADDR_WIDTH-1:0];
            wr_data = 64'hAAAA_BBBB_CCCC_0000 + i;
            @(posedge clk);
        end
        @(negedge clk);
        wr_en = 0;
        load_done = 1;
        load_is_last = 0;
        @(posedge clk);
        @(negedge clk);
        load_done = 0;
        #1;

        if (!compute_ready || compute_is_last !== 1'b0) begin
            $display("[FAILED] Bank 0 should be compute_ready=1, compute_is_last=0.");
            errors++;
        end
        if (!load_ready || compute_bank_sel !== 1'b0 || load_bank_sel !== 1'b1) begin
            $display("[FAILED] Bank pointers invalid before overlap (comp=%b load=%b).", compute_bank_sel, load_bank_sel);
            errors++;
        end

        // Step 2: Simultaneous Read Bank 0 AND Load Bank 1 (is_last = 1)
        $display("[INFO] Simulating Overlap: Read Bank 0 AND Load Bank 1...");
        for (int i = 0; i < DEPTH; i++) begin
            @(negedge clk);
            wr_en = 1;
            wr_addr = i[ADDR_WIDTH-1:0];
            wr_data = 64'h1111_2222_3333_4444 + i;
            rd_en = 1;
            rd_addr = i[ADDR_WIDTH-1:0];
            @(posedge clk);
            #1;
            if (rd_data !== 64'hAAAA_BBBB_CCCC_0000 + i) begin
                $display("[FAILED] Bank 0 read mismatch at addr %0d: exp=%h got=%h",
                         i, 64'hAAAA_BBBB_CCCC_0000 + i, rd_data);
                errors++;
            end
        end
        @(negedge clk);
        wr_en = 0;
        rd_en = 0;

        // Dual completion in the same cycle
        compute_done = 1;
        load_done = 1;
        load_is_last = 1;
        @(posedge clk);
        @(negedge clk);
        compute_done = 0;
        load_done = 0;
        load_is_last = 0;
        #1;

        // Step 3: Bank 1 should compute (with is_last=1), Bank 0 should load
        if (!compute_ready || compute_is_last !== 1'b1) begin
            $display("[FAILED] Bank 1 should be compute_ready=1, compute_is_last=1.");
            errors++;
        end
        if (!load_ready || compute_bank_sel !== 1'b1 || load_bank_sel !== 1'b0) begin
            $display("[FAILED] Bank swap failed (comp=%b load=%b).", compute_bank_sel, load_bank_sel);
            errors++;
        end

        $display("[INFO] Reading Bank 1 to verify swap...");
        for (int i = 0; i < DEPTH; i++) begin
            @(negedge clk);
            rd_en = 1;
            rd_addr = i[ADDR_WIDTH-1:0];
            @(posedge clk);
            #1;
            if (rd_data !== 64'h1111_2222_3333_4444 + i) begin
                $display("[FAILED] Bank 1 read mismatch at addr %0d: exp=%h got=%h",
                         i, 64'h1111_2222_3333_4444 + i, rd_data);
                errors++;
            end
        end
        @(negedge clk);
        rd_en = 0;

        if (errors == 0) begin
            $display("[PASSED] Ping Pong Buffer memory mapping and control verified.");
        end else begin
            $display("[FAILED] Ping Pong Buffer testbench failed with %0d error(s).", errors);
            $fatal(1, "ping_pong_tb failed");
        end
        $display("=================================================");
        $finish;
    end

endmodule
