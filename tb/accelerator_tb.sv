`timescale 1ns / 1ps

module accelerator_tb #(
    parameter int ARRAY_ROWS       = 8,
    parameter int ARRAY_COLS       = 8,
    parameter int DATA_WIDTH       = 8,
    parameter int ACC_WIDTH        = 32,
    parameter int REQUANT_EN       = 0,
    parameter int REQUANT_SHIFT    = 0,
    parameter int RELU_EN          = 0,
    parameter int MAX_TRANSACTIONS = 2048,
    parameter int MAX_TILES        = 8192
);
    localparam time CLK_PERIOD     = 10ns;
    localparam int AXIS_DATA_WIDTH = ARRAY_ROWS * DATA_WIDTH;
    localparam int OUT_ELEM_WIDTH  = (REQUANT_EN != 0) ? DATA_WIDTH : ACC_WIDTH;
    localparam int M_AXIS_WIDTH    = ARRAY_COLS * OUT_ELEM_WIDTH;

    logic clk, rst;

    logic [AXIS_DATA_WIDTH-1:0] s_axis_tdata;
    logic                       s_axis_tvalid;
    logic                       s_axis_tready;
    logic                       s_axis_tlast;

    logic [M_AXIS_WIDTH-1:0]    m_axis_tdata;
    logic                       m_axis_tvalid;
    logic                       m_axis_tready;
    logic                       m_axis_tlast;

    systolic_accelerator_top #(
        .ARRAY_ROWS(ARRAY_ROWS),
        .ARRAY_COLS(ARRAY_COLS),
        .DATA_WIDTH(DATA_WIDTH),
        .ACC_WIDTH(ACC_WIDTH),
        .REQUANT_EN(REQUANT_EN),
        .REQUANT_SHIFT(REQUANT_SHIFT),
        .RELU_EN(RELU_EN)
    ) dut (.*);

    initial begin
        clk = 0;
        forever #(CLK_PERIOD/2) clk = ~clk;
    end

    logic [AXIS_DATA_WIDTH-1:0] mem_A [0:(MAX_TILES*ARRAY_ROWS)-1];
    logic [AXIS_DATA_WIDTH-1:0] mem_B [0:(MAX_TILES*ARRAY_COLS)-1];
    logic [31:0]                mem_K_tiles [0:MAX_TRANSACTIONS-1];

    int num_transactions;
    int fd_out, fd_k;
    int errors = 0;

`ifndef __ICARUS__
    property cov_axi_valid;
        @(posedge clk) s_axis_tvalid;
    endproperty
    cover property (cov_axi_valid);

    property cov_axi_ready;
        @(posedge clk) s_axis_tready;
    endproperty
    cover property (cov_axi_ready);

    property cov_axi_last;
        @(posedge clk) s_axis_tlast;
    endproperty
    cover property (cov_axi_last);

    property cov_axi_transfer;
        @(posedge clk) (s_axis_tvalid && s_axis_tready);
    endproperty
    cover property (cov_axi_transfer);

    property cov_axi_stall;
        @(posedge clk) (s_axis_tvalid && !s_axis_tready);
    endproperty
    cover property (cov_axi_stall);
`endif

    task automatic send_dummy_tile(input logic is_last_tile);
        for (int i = 0; i < ARRAY_ROWS; i++) begin
            @(negedge clk);
            s_axis_tvalid = 1;
            s_axis_tdata  = {(AXIS_DATA_WIDTH/8){8'h01}};
            s_axis_tlast  = 0;
            do @(posedge clk); while (!s_axis_tready);
        end
        for (int i = 0; i < ARRAY_COLS; i++) begin
            @(negedge clk);
            s_axis_tvalid = 1;
            s_axis_tdata  = {(AXIS_DATA_WIDTH/8){8'h01}};
            s_axis_tlast  = (i == ARRAY_COLS - 1) ? is_last_tile : 1'b0;
            do @(posedge clk); while (!s_axis_tready);
        end
        @(negedge clk);
        s_axis_tvalid = 0;
        s_axis_tlast  = 0;
    endtask

    task automatic apply_reset_and_verify_idle(input string label);
        @(negedge clk);
        s_axis_tvalid = 0;
        s_axis_tlast  = 0;
        m_axis_tready = 1;
        rst = 1;
        repeat (3) @(posedge clk);
        @(negedge clk);
        rst = 0;
        for (int c = 0; c < (3 * ARRAY_ROWS + 4); c++) begin
            @(posedge clk);
            #1;
            if (m_axis_tvalid !== 1'b0) begin
                $display("  [FAILED] %s: spurious m_axis_tvalid after reset at cycle %0d!", label, c);
                errors++;
            end
        end
    endtask

    initial begin
        $readmemh("verification/test_vectors/A.hex", mem_A);
        $readmemh("verification/test_vectors/B.hex", mem_B);

        // Count transactions dynamically from K_tiles.hex
        num_transactions = 0;
        fd_k = $fopen("verification/test_vectors/K_tiles.hex", "r");
        if (fd_k == 0) $fatal(1, "Failed to open verification/test_vectors/K_tiles.hex");
        while (!$feof(fd_k) && num_transactions < MAX_TRANSACTIONS) begin
            logic [31:0] kval;
            if ($fscanf(fd_k, "%x\n", kval) == 1) begin
                mem_K_tiles[num_transactions] = kval;
                num_transactions++;
            end
        end
        $fclose(fd_k);
        if (num_transactions == 0) $fatal(1, "No transactions found in K_tiles.hex");

        fd_out = $fopen("verification/test_vectors/C_rtl.hex", "w");
        if (fd_out == 0) $fatal(1, "Failed to open verification/test_vectors/C_rtl.hex");

        rst = 1;
        s_axis_tvalid = 0;
        s_axis_tdata  = '0;
        s_axis_tlast  = 0;
        m_axis_tready = 1;

        repeat (2) @(posedge clk);
        @(negedge clk);
        rst = 0;

        $display("=================================================");
        $display("       FULL SYSTEM ACCELERATOR TESTBENCH         ");
        $display("  Array: %0dx%0d, Transactions: %0d              ", ARRAY_ROWS, ARRAY_COLS, num_transactions);
        $display("=================================================");

        // 1. Mid-LOAD_A Reset Test
        $display("[INFO] Running Mid-LOAD_A Reset Test...");
        @(negedge clk);
        s_axis_tvalid = 1;
        s_axis_tdata  = {AXIS_DATA_WIDTH{1'b1}};
        do @(posedge clk); while (!s_axis_tready);
        do @(posedge clk); while (!s_axis_tready);
        apply_reset_and_verify_idle("Mid-LOAD_A Reset");

        // 2. Mid-COMPUTE Reset Test
        $display("[INFO] Running Mid-COMPUTE Reset Test...");
        send_dummy_tile(1'b1);
        repeat (ARRAY_ROWS + 2) @(posedge clk);
        apply_reset_and_verify_idle("Mid-COMPUTE Reset");

        // 3. Mid-DRAIN Reset Test
        $display("[INFO] Running Mid-DRAIN Reset Test...");
        m_axis_tready = 1;
        send_dummy_tile(1'b1);
        do @(posedge clk); while (!m_axis_tvalid);
        @(posedge clk); // Drain 2 beats then reset mid-DRAIN
        apply_reset_and_verify_idle("Mid-DRAIN Reset");
        $display("[INFO] All mid-flight reset tests passed. Running %0d transactions...", num_transactions);

        fork
            begin : push_thread
                int tile_ptr;
                int k_tiles;
                tile_ptr = 0;
                for (int t = 0; t < num_transactions; t++) begin
                    k_tiles = mem_K_tiles[t];
                    if (t < 8 || (t % 200) == 0)
                        $display("[INFO] Pumping Transaction %0d (K-tiles: %0d)...", t, k_tiles);

                    for (int k = 0; k < k_tiles; k++) begin
                        for (int i = 0; i < ARRAY_ROWS; i++) begin
                            @(negedge clk);
                            s_axis_tvalid = 1;
                            s_axis_tdata  = mem_A[tile_ptr*ARRAY_ROWS + i];
                            s_axis_tlast  = 0;
                            do @(posedge clk); while (!s_axis_tready);

                            if ($urandom_range(0, 100) < 20) begin
                                @(negedge clk);
                                s_axis_tvalid = 0;
                                repeat ($urandom_range(1, 3)) @(negedge clk);
                            end
                        end

                        for (int i = 0; i < ARRAY_COLS; i++) begin
                            @(negedge clk);
                            s_axis_tvalid = 1;
                            s_axis_tdata  = mem_B[tile_ptr*ARRAY_COLS + i];
                            s_axis_tlast  = (i == ARRAY_COLS - 1 && k == k_tiles - 1);
                            do @(posedge clk); while (!s_axis_tready);
                        end
                        @(negedge clk);
                        s_axis_tvalid = 0;
                        s_axis_tlast  = 0;

                        tile_ptr++;

                        if ($urandom_range(0, 100) < 50) begin
                            repeat ($urandom_range(1, 10)) @(negedge clk);
                        end
                    end
                end
            end

            begin : pull_thread
                for (int t = 0; t < num_transactions; t++) begin
                    for (int i = 0; i < ARRAY_ROWS; i++) begin
                        if ($urandom_range(0, 100) < 30) begin
                            @(negedge clk);
                            m_axis_tready = 0;
                            repeat ($urandom_range(1, 4)) @(negedge clk);
                            m_axis_tready = 1;
                        end

                        do begin
                            @(posedge clk);
                            #1;
                        end while (!(m_axis_tvalid && m_axis_tready));

                        for (int c = ARRAY_COLS - 1; c >= 0; c--) begin
                            if (REQUANT_EN != 0)
                                $fwrite(fd_out, "%02x", m_axis_tdata[c*OUT_ELEM_WIDTH +: OUT_ELEM_WIDTH]);
                            else
                                $fwrite(fd_out, "%08x", m_axis_tdata[c*OUT_ELEM_WIDTH +: OUT_ELEM_WIDTH]);
                        end
                        $fwrite(fd_out, "\n");

                        if (i == ARRAY_ROWS - 1 && m_axis_tlast !== 1'b1) begin
                            $display("  [FAILED] TLAST was not asserted on the final row of trans %0d!", t);
                            errors++;
                        end
                    end
                    if (t < 8 || (t % 200) == 0)
                        $display("[INFO] Transaction %0d output drained.", t);
                end
            end
        join

        $fclose(fd_out);
        if (errors == 0) begin
            $display("[PASSED] Full system executed %0d transactions cleanly.", num_transactions);
        end else begin
            $display("[FAILED] Full system testbench had %0d error(s).", errors);
            $fatal(1, "accelerator_tb failed");
        end
        $display("=================================================");

        repeat (10) @(posedge clk);
        $finish;
    end

    initial begin
        if ($test$plusargs("DUMP_VCD")) begin
            $dumpfile("accelerator.vcd");
            $dumpvars(0, accelerator_tb);
        end
    end
endmodule
