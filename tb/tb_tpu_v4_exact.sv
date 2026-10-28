`timescale 1ns/1ps

module tb_tpu_v4_exact;

    localparam int N       = 4;
    localparam int DATA_W  = 8;
    localparam int ACC_W   = 32;
    localparam int VEC_W   = N * DATA_W;  // 32
    localparam int ACC_VEC = N * ACC_W;   // 128

    logic clk;
    logic rst_n;

    logic        start;
    logic [2:0]  opcode;
    logic [5:0]  src_ub_addr;
    logic [5:0]  dest_ub_addr;
    logic [3:0]  src_wb_addr;
    logic [3:0]  k_length;
    logic [1:0]  act_mode;
    logic [4:0]  shift_amount;
    logic [ACC_VEC-1:0] bias_data;

    logic busy;
    logic done;

    logic        host_ub_wr;
    logic        host_ub_rd;
    logic [5:0]  host_ub_addr;
    logic [VEC_W-1:0] host_ub_wdata;
    logic [VEC_W-1:0] host_ub_rdata;

    logic        host_wb_wr;
    logic [3:0]  host_wb_addr;
    logic [VEC_W-1:0] host_wb_wdata;

    always #5 clk = ~clk;

    tpu_v4_core #(
        .N(N),
        .DATA_W(DATA_W),
        .ACC_W(ACC_W)
    ) uut (
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .opcode(opcode),
        .src_ub_addr(src_ub_addr),
        .dest_ub_addr(dest_ub_addr),
        .src_wb_addr(src_wb_addr),
        .k_length(k_length),
        .act_mode(act_mode),
        .shift_amount(shift_amount),
        .bias_data(bias_data),
        .busy(busy),
        .done(done),
        .host_ub_wr(host_ub_wr),
        .host_ub_rd(host_ub_rd),
        .host_ub_addr(host_ub_addr),
        .host_ub_wdata(host_ub_wdata),
        .host_ub_rdata(host_ub_rdata),
        .host_wb_wr(host_wb_wr),
        .host_wb_addr(host_wb_addr),
        .host_wb_wdata(host_wb_wdata)
    );

    logic signed [DATA_W-1:0] expected_c [0:3][0:3];
    logic signed [DATA_W-1:0] val;
    integer r, c;
    integer pass_count, fail_count;

    initial begin
        $dumpfile("tpu_v4.vcd");
        $dumpvars(0, tb_tpu_v4_exact);

        // Expected C = A * W:
        // Row 0: 5, 8, 4, 7
        expected_c[0][0] = 8'sd5; expected_c[0][1] = 8'sd8; expected_c[0][2] = 8'sd4; expected_c[0][3] = 8'sd7;
        // Row 1: 6, 3, 3, 4
        expected_c[1][0] = 8'sd6; expected_c[1][1] = 8'sd3; expected_c[1][2] = 8'sd3; expected_c[1][3] = 8'sd4;
        // Row 2: 5, 8, 8, 3
        expected_c[2][0] = 8'sd5; expected_c[2][1] = 8'sd8; expected_c[2][2] = 8'sd8; expected_c[2][3] = 8'sd3;
        // Row 3: 4, 3, 3, 6
        expected_c[3][0] = 8'sd4; expected_c[3][1] = 8'sd3; expected_c[3][2] = 8'sd3; expected_c[3][3] = 8'sd6;

        clk = 0;
        rst_n = 0;
        start = 0;
        opcode = 0;
        src_ub_addr = 0;
        dest_ub_addr = 0;
        src_wb_addr = 0;
        k_length = 4;
        act_mode = 2'b01; // ReLU
        shift_amount = 0;
        bias_data = '0;
        host_ub_wr = 0;
        host_ub_rd = 0;
        host_wb_wr = 0;
        pass_count = 0;
        fail_count = 0;

        $display("===============================================================");
        $display(" Testing Google TPU v4 Exact Architecture (4x4 TensorCore)   ");
        $display("===============================================================");

        #25;
        rst_n = 1;
        #10;

        // Step 1: Write Weights W into Weight Buffer
        $display("[Step 1] Loading 4x4 Weight Matrix W into Weight Buffer...");
        @(negedge clk);
        host_wb_wr = 1; host_wb_addr = 0;
        host_wb_wdata = {8'sd0, 8'sd1, 8'sd2, 8'sd1}; // Row 0: [1, 2, 1, 0]
        @(negedge clk);
        host_wb_wr = 1; host_wb_addr = 1;
        host_wb_wdata = {8'sd1, 8'sd2, 8'sd1, 8'sd0}; // Row 1: [0, 1, 2, 1]
        @(negedge clk);
        host_wb_wr = 1; host_wb_addr = 2;
        host_wb_wdata = {8'sd1, 8'sd1, 8'sd0, 8'sd2}; // Row 2: [2, 0, 1, 1]
        @(negedge clk);
        host_wb_wr = 1; host_wb_addr = 3;
        host_wb_wdata = {8'sd2, 8'sd0, 8'sd1, 8'sd1}; // Row 3: [1, 1, 0, 2]
        @(negedge clk);
        host_wb_wr = 0;

        // Step 2: Write Activations A into Unified Buffer (UB address 0..3)
        $display("[Step 2] Loading 4x4 Activation Matrix A into Unified Buffer...");
        @(negedge clk);
        host_ub_wr = 1; host_ub_addr = 0;
        host_ub_wdata = {8'sd3, 8'sd0, 8'sd1, 8'sd2}; // Row 0: [2, 1, 0, 3]
        @(negedge clk);
        host_ub_wr = 1; host_ub_addr = 1;
        host_ub_wdata = {8'sd1, 8'sd2, 8'sd0, 8'sd1}; // Row 1: [1, 0, 2, 1]
        @(negedge clk);
        host_ub_wr = 1; host_ub_addr = 2;
        host_ub_wdata = {8'sd0, 8'sd1, 8'sd2, 8'sd3}; // Row 2: [3, 2, 1, 0]
        @(negedge clk);
        host_ub_wr = 1; host_ub_addr = 3;
        host_ub_wdata = {8'sd2, 8'sd1, 8'sd1, 8'sd0}; // Row 3: [0, 1, 1, 2]
        @(negedge clk);
        host_ub_wr = 0;

        #20;
        // Step 3: Issue CMD_LOAD_WEIGHTS to stream weights into MXU
        $display("[Step 3] Issuing CMD_LOAD_WEIGHTS instruction...");
        @(negedge clk);
        start = 1;
        opcode = 3'b001; // LOAD_WEIGHTS
        src_wb_addr = 0;
        @(negedge clk);
        start = 0;

        wait(done);
        $display("         Weights loaded and swapped into active registers!");

        #20;
        // Step 4: Issue CMD_MATMUL to perform A * W -> C (dest UB address 16)
        $display("[Step 4] Issuing CMD_MATMUL instruction (A * W -> C)...");
        @(negedge clk);
        start = 1;
        opcode = 3'b010; // MATMUL
        src_ub_addr = 0;
        dest_ub_addr = 16;
        k_length = 4;
        @(negedge clk);
        start = 0;

        wait(done);
        $display("         MatMul completed and results written back to Unified Buffer!");

        #20;
        // Step 5: Read back matrix C from Unified Buffer and check results
        $display("\n================ Verifying Result Matrix C ================");
        for (r = 0; r < 4; r = r + 1) begin
            @(negedge clk);
            host_ub_rd = 1;
            host_ub_addr = 16 + r;
            #1;
            $write("Row %0d: [", r);
            for (c = 0; c < 4; c = c + 1) begin
                val = host_ub_rdata[c*8 +: 8];
                $write(" %0d ", val);
                if (val == expected_c[r][c]) begin
                    pass_count = pass_count + 1;
                end else begin
                    $display("\n[FAIL] Mismatch at [%0d][%0d]: expected %0d, got %0d", r, c, expected_c[r][c], val);
                    fail_count = fail_count + 1;
                end
            end
            $display("] (Expected: [%0d, %0d, %0d, %0d])",
                expected_c[r][0], expected_c[r][1], expected_c[r][2], expected_c[r][3]);
        end
        host_ub_rd = 0;

        $display("===============================================================");
        $display(" Matrix Verification Summary: %0d Passed, %0d Failed", pass_count, fail_count);
        $display("===============================================================");

        if (fail_count == 0) begin
            $display("ALL TPU v4 TESTS PASSED (100%% MATCH)");
        end else begin
            $display("TEST FAILED");
        end

        $finish;
    end

endmodule
