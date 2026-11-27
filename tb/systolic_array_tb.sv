`timescale 1ns / 1ps

module systolic_array_tb;

    parameter int ARRAY_ROWS = 8;
    parameter int ARRAY_COLS = 8;
    parameter int DATA_WIDTH = 8;
    parameter int ACC_WIDTH  = 32;
    parameter time CLK_PERIOD = 10ns;

    localparam int N = ARRAY_ROWS;

    logic                          clk;
    logic                          rst;
    logic                          en;
    logic                          clear;
    logic                          drain;

    logic signed [DATA_WIDTH-1:0]  a_in [ARRAY_ROWS];
    logic signed [DATA_WIDTH-1:0]  b_in [ARRAY_COLS];
    logic signed [ACC_WIDTH-1:0]   acc_out [ARRAY_COLS];

    logic [ARRAY_ROWS*DATA_WIDTH-1:0] a_in_flat;
    logic [ARRAY_COLS*DATA_WIDTH-1:0] b_in_flat;
    logic [ARRAY_COLS*ACC_WIDTH-1:0]  flat_acc_out;

    genvar gi;
    generate
        for (gi = 0; gi < ARRAY_ROWS; gi++) begin : gen_pack_a
            assign a_in_flat[gi*DATA_WIDTH +: DATA_WIDTH] = a_in[gi];
        end
        for (gi = 0; gi < ARRAY_COLS; gi++) begin : gen_pack_bc
            assign b_in_flat[gi*DATA_WIDTH +: DATA_WIDTH] = b_in[gi];
            assign acc_out[gi] = flat_acc_out[gi*ACC_WIDTH +: ACC_WIDTH];
        end
    endgenerate

    systolic_array #(
        .ARRAY_ROWS(ARRAY_ROWS),
        .ARRAY_COLS(ARRAY_COLS),
        .DATA_WIDTH(DATA_WIDTH),
        .ACC_WIDTH(ACC_WIDTH)
    ) dut (
        .clk(clk),
        .rst(rst),
        .en(en),
        .clear(clear),
        .drain(drain),
        .a_in_flat(a_in_flat),
        .b_in_flat(b_in_flat),
        .flat_acc_out(flat_acc_out)
    );

    initial begin
        clk = 0;
        forever #(CLK_PERIOD/2) clk = ~clk;
    end

    logic signed [DATA_WIDTH-1:0] A_mat [N][N];
    logic signed [DATA_WIDTH-1:0] B_mat [N][N];
    logic signed [ACC_WIDTH-1:0]  C_expected [N][N];
    logic signed [ACC_WIDTH-1:0]  C_actual [N][N];

    int total_errors = 0;

    task automatic compute_matrices();
        int t, r, c;
        int max_cycles;
        max_cycles = 3 * N;

        @(negedge clk);
        clear = 1;
        drain = 0;
        en = 0;
        @(posedge clk);

        @(negedge clk);
        clear = 0;
        en = 1;

        for (t = 0; t < max_cycles; t++) begin
            @(negedge clk);
            for (r = 0; r < N; r++) begin
                if (t >= r && (t - r) < N)
                    a_in[r] = A_mat[r][t - r];
                else
                    a_in[r] = '0;
            end

            for (c = 0; c < N; c++) begin
                if (t >= c && (t - c) < N)
                    b_in[c] = B_mat[t - c][c];
                else
                    b_in[c] = '0;
            end
            @(posedge clk);
        end

        @(negedge clk);
        en = 0;
    endtask

    task automatic drain_array();
        int t, c;
        @(negedge clk);
        drain = 1;
        // Row N-1 is already at flat_acc_out before the first drain clock edge
        for (t = N - 1; t >= 0; t--) begin
            #1;
            for (c = 0; c < N; c++) begin
                C_actual[t][c] = acc_out[c];
            end
            @(posedge clk);
        end
        @(negedge clk);
        drain = 0;
    endtask

    task automatic check_results(input string test_name);
        int r, c;
        int errors;
        errors = 0;
        for (r = 0; r < N; r++) begin
            for (c = 0; c < N; c++) begin
                if (C_actual[r][c] !== C_expected[r][c]) begin
                    $display("  Mismatch at C[%0d][%0d]: Exp=%0d, Got=%0d", r, c, C_expected[r][c], C_actual[r][c]);
                    errors++;
                end
            end
        end
        if (errors == 0) begin
            $display("[PASSED] %s", test_name);
        end else begin
            $display("[FAILED] %s with %0d errors.", test_name, errors);
            total_errors += errors;
        end
    endtask

    initial begin
        int r, c;
        rst = 1;
        en = 0;
        clear = 0;
        drain = 0;
        for (int i = 0; i < N; i++) begin
            a_in[i] = '0;
            b_in[i] = '0;
        end
        repeat (2) @(posedge clk);
        @(negedge clk);
        rst = 0;

        $display("=================================================");
        $display("       %0dx%0d SYSTOLIC ARRAY TESTBENCH        ", ARRAY_ROWS, ARRAY_COLS);
        $display("=================================================");

        // Test 1: Sequential * Identity
        for (r = 0; r < N; r++) begin
            for (c = 0; c < N; c++) begin
                A_mat[r][c] = 8'(r*N + c + 1);
                B_mat[r][c] = (r == c) ? 8'sd1 : 8'sd0;
                C_expected[r][c] = A_mat[r][c];
            end
        end
        compute_matrices();
        drain_array();
        check_results("Sequential * Identity");

        // Test 2: All 1s * All 1s
        for (r = 0; r < N; r++) begin
            for (c = 0; c < N; c++) begin
                A_mat[r][c] = 8'sd1;
                B_mat[r][c] = 8'sd1;
                C_expected[r][c] = N;
            end
        end
        compute_matrices();
        drain_array();
        check_results("All 1s * All 1s");

        $display("=================================================");
        if (total_errors == 0) begin
            $display("       %0dx%0d SYSTOLIC ARRAY PASSED           ", ARRAY_ROWS, ARRAY_COLS);
        end else begin
            $display("       %0dx%0d SYSTOLIC ARRAY FAILED (%0d)     ", ARRAY_ROWS, ARRAY_COLS, total_errors);
            $fatal(1, "systolic_array_tb failed");
        end
        $finish;
    end
endmodule
