`timescale 1ns / 1ps

module axi_stream_tb;

    localparam time CLK_PERIOD = 10ns;
    localparam int AXIS_DATA_WIDTH = 64;
    localparam int M_AXIS_DATA_WIDTH = 256;

    logic clk;
    logic rst;

    // Input TB Signals
    logic [AXIS_DATA_WIDTH-1:0] s_axis_tdata;
    logic                       s_axis_tvalid;
    logic                       s_axis_tready;
    logic                       s_axis_tlast;

    logic                       load_ready;
    logic                       load_done;
    logic                       load_is_last;
    logic                       wr_en_a;
    logic [2:0]                 wr_addr_a;
    logic [AXIS_DATA_WIDTH-1:0] wr_data_a;
    logic                       wr_en_b;
    logic [2:0]                 wr_addr_b;
    logic [AXIS_DATA_WIDTH-1:0] wr_data_b;

    // Output TB Signals
    logic [M_AXIS_DATA_WIDTH-1:0] internal_data;
    logic                         internal_valid;
    logic                         internal_ready;
    logic                         internal_last;

    logic [M_AXIS_DATA_WIDTH-1:0] m_axis_tdata;
    logic                         m_axis_tvalid;
    logic                         m_axis_tready;
    logic                         m_axis_tlast;

    int errors = 0;

    axi_stream_input #(
        .AXIS_DATA_WIDTH(AXIS_DATA_WIDTH),
        .ARRAY_ROWS(8),
        .ARRAY_COLS(8),
        .ADDR_WIDTH(3)
    ) in_dut (
        .*
    );

    axi_stream_output #(
        .M_AXIS_DATA_WIDTH(M_AXIS_DATA_WIDTH)
    ) out_dut (
        .*
    );

    initial begin
        clk = 0;
        forever #(CLK_PERIOD/2) clk = ~clk;
    end

    initial begin
        rst = 1;
        s_axis_tdata = '0;
        s_axis_tvalid = 0;
        s_axis_tlast = 0;
        load_ready = 0;

        internal_data = '0;
        internal_valid = 0;
        internal_last = 0;
        m_axis_tready = 1;

        repeat (2) @(posedge clk);
        @(negedge clk);
        rst = 0;

        $display("=================================================");
        $display("          AXI4-STREAM INTERFACE TESTBENCH        ");
        $display("=================================================");

        // 1. TEST AXI INPUT (Load A then Load B)
        $display("[INFO] Starting AXI Input Test...");
        @(negedge clk);
        load_ready = 1;
        @(posedge clk); // IDLE -> LOAD_A

        for (int i = 0; i < 8; i++) begin
            @(negedge clk);
            s_axis_tvalid = 1;
            s_axis_tdata = 64'hAAAA_0000 + i;
            s_axis_tlast = 0;
            #1;
            if (!s_axis_tready || !wr_en_a || wr_addr_a !== i[2:0]) begin
                $display("[FAILED] wr_en_a/addr mismatch at beat %0d", i);
                errors++;
            end
            @(posedge clk);
        end

        for (int i = 0; i < 8; i++) begin
            @(negedge clk);
            s_axis_tvalid = 1;
            s_axis_tdata = 64'hBBBB_0000 + i;
            s_axis_tlast = (i == 7);
            #1;
            if (!s_axis_tready || !wr_en_b || wr_addr_b !== i[2:0]) begin
                $display("[FAILED] wr_en_b/addr mismatch at beat %0d", i);
                errors++;
            end
            if (i == 7 && (!load_done || !load_is_last)) begin
                $display("[FAILED] load_done/load_is_last missed on final beat.");
                errors++;
            end
            @(posedge clk);
        end

        @(negedge clk);
        s_axis_tvalid = 0;
        s_axis_tlast = 0;
        load_ready = 0;

        // 2. TEST AXI OUTPUT (Skid Buffer Backpressure)
        $display("[INFO] Starting AXI Output Skid Buffer Test...");
        @(negedge clk);
        m_axis_tready = 0;

        // Push word 1 -> primary output register
        internal_valid = 1;
        internal_data  = 256'h1111;
        internal_last  = 0;
        @(posedge clk);

        // Push word 2 -> skid register (since m_axis is stalled)
        @(negedge clk);
        internal_valid = 1;
        internal_data  = 256'h2222;
        internal_last  = 1;
        @(posedge clk);
        #1;
        if (internal_ready !== 1'b0) begin
            $display("[FAILED] internal_ready should be 0 when skid buffer is full");
            errors++;
        end else begin
            $display("[PASSED] Skid buffer properly backpressured internal array.");
        end

        // Verify word 1 is held on m_axis while stalled
        if (m_axis_tvalid !== 1'b1 || m_axis_tdata !== 256'h1111 || m_axis_tlast !== 1'b0) begin
            $display("[FAILED] Word 1 corrupted during stall: %h", m_axis_tdata);
            errors++;
        end

        // Release stall and verify word 1 consumed, then word 2 flushed
        @(negedge clk);
        internal_valid = 0;
        m_axis_tready = 1;
        @(posedge clk);
        #1;
        if (m_axis_tvalid !== 1'b1 || m_axis_tdata !== 256'h2222 || m_axis_tlast !== 1'b1) begin
            $display("[FAILED] Skid buffer flush failed: valid=%b data=%h last=%b",
                     m_axis_tvalid, m_axis_tdata, m_axis_tlast);
            errors++;
        end else begin
            $display("[PASSED] Skid buffer correctly flushed word 2 with TLAST.");
        end

        @(posedge clk);
        #1;
        if (m_axis_tvalid !== 1'b0) begin
            $display("[FAILED] m_axis_tvalid should deassert after draining skid buffer.");
            errors++;
        end

        $display("=================================================");
        if (errors == 0) begin
            $display("          AXI4-STREAM TESTBENCH PASSED           ");
        end else begin
            $display("          AXI4-STREAM TESTBENCH FAILED (%0d)     ", errors);
            $fatal(1, "axi_stream_tb failed");
        end
        $display("=================================================");
        $finish;
    end

endmodule
