`timescale 1ns/1ps

module tb_tpu_hbm_matrix_accelerator;

    localparam int N = 2;
    localparam int MAX_DIM = 4;
    localparam int LOCAL_DEPTH = 64;
    localparam int ADDR_W = 16;

    logic clk = 0;
    logic rst_n = 0;

    logic matrix_start;
    logic [2:0] M, K, P;
    logic [ADDR_W-1:0] a_hbm_base, b_hbm_base, c_hbm_base;
    logic matrix_busy, matrix_done, matrix_error;

    logic dma_cmd_start, dma_cmd_to_hbm;
    logic [ADDR_W-1:0] dma_hbm_base;
    logic [5:0] dma_local_base;
    logic [31:0] dma_word_count;
    logic dma_busy, dma_done, dma_error;

    logic local_wr_en;
    logic [5:0] local_wr_addr, local_rd_addr;
    logic [31:0] local_wr_data, local_rd_data;

    tpu_hbm_matrix_accelerator #(
        .N(N),
        .MAX_DIM(MAX_DIM),
        .DATA_W(8),
        .ACC_W(32),
        .HBM_ADDR_W(ADDR_W),
        .BURST_LEN(4),
        .LOCAL_DEPTH(LOCAL_DEPTH)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),

        .matrix_start(matrix_start),
        .M(M), .K(K), .P(P),
        .a_hbm_base(a_hbm_base),
        .b_hbm_base(b_hbm_base),
        .c_hbm_base(c_hbm_base),
        .matrix_busy(matrix_busy),
        .matrix_done(matrix_done),
        .matrix_error(matrix_error),

        .dma_cmd_start(dma_cmd_start),
        .dma_cmd_to_hbm(dma_cmd_to_hbm),
        .dma_hbm_base(dma_hbm_base),
        .dma_local_base(dma_local_base),
        .dma_word_count(dma_word_count),
        .dma_busy(dma_busy),
        .dma_done(dma_done),
        .dma_error(dma_error),

        .local_wr_en(local_wr_en),
        .local_wr_addr(local_wr_addr),
        .local_wr_data(local_wr_data),
        .local_rd_addr(local_rd_addr),
        .local_rd_data(local_rd_data)
    );

    always #5 clk = ~clk;

    task automatic write_local(
        input logic [5:0] addr,
        input logic [31:0] data
    );
        @(negedge clk);
        local_wr_addr = addr;
        local_wr_data = data;
        local_wr_en = 1;
        @(negedge clk);
        local_wr_en = 0;
    endtask

    task automatic dma_transfer(
        input logic to_hbm,
        input logic [ADDR_W-1:0] hbm_addr,
        input logic [5:0] local_addr,
        input logic [31:0] count
    );
        @(negedge clk);
        dma_cmd_to_hbm = to_hbm;
        dma_hbm_base = hbm_addr;
        dma_local_base = local_addr;
        dma_word_count = count;
        dma_cmd_start = 1;
        @(negedge clk);
        dma_cmd_start = 0;

        begin : wait_dma_completion
            integer cycles;
            cycles = 0;
            while (!dma_done && cycles < 5000) begin
                @(negedge clk);
                cycles = cycles + 1;
            end
            if (!dma_done)
                $fatal(1, "DMA timeout");
            if (dma_error)
                $fatal(1, "DMA reported an error");
        end

        @(negedge clk);
    endtask

    task automatic read_local_check(
        input logic [5:0] addr,
        input logic [31:0] expected
    );
        @(negedge clk);
        local_rd_addr = addr;
        #1;
        if (local_rd_data !== expected)
            $fatal(1, "local[%0d]: expected %0d, got %0d",
                   addr, expected, local_rd_data);
    endtask

    initial begin
        matrix_start = 0;
        M = 2; K = 2; P = 2;
        a_hbm_base = 0;
        b_hbm_base = 16;
        c_hbm_base = 32;

        dma_cmd_start = 0;
        dma_cmd_to_hbm = 0;
        dma_hbm_base = 0;
        dma_local_base = 0;
        dma_word_count = 0;

        local_wr_en = 0;
        local_wr_addr = 0;
        local_wr_data = 0;
        local_rd_addr = 0;

        repeat (5) @(negedge clk);
        rst_n = 1;
        repeat (2) @(negedge clk);

        // Initialize the complete transferred regions, including padding.
        for (int i = 0; i < 8; i++) begin
            write_local(6'(i), 0);
            write_local(6'(16+i), 0);
        end

        // A = [[1,2],[3,4]], row stride = 4.
        write_local(0, 1);
        write_local(1, 2);
        write_local(4, 3);
        write_local(5, 4);

        // B = [[5,6],[7,8]], row stride = 4.
        write_local(16, 5);
        write_local(17, 6);
        write_local(20, 7);
        write_local(21, 8);

        // Stage both matrices in HBM through the real DMA path.
        dma_transfer(1, a_hbm_base, 0, 8);
        $display("PASS: matrix A staged in HBM");

        dma_transfer(1, b_hbm_base, 16, 8);
        $display("PASS: matrix B staged in HBM");

        // Run the complete HBM -> local -> MXU -> local -> HBM path.
        @(negedge clk);
        matrix_start = 1;
        @(negedge clk);
        matrix_start = 0;

        begin : wait_matrix_completion
            integer cycles;
            cycles = 0;
            while (!matrix_done && cycles < 20000) begin
                @(negedge clk);
                cycles = cycles + 1;
            end
            if (!matrix_done)
                $fatal(1, "Matrix job timeout");
            if (matrix_error)
                $fatal(1, "Matrix job reported an error");
        end

        $display("PASS: matrix computation and HBM writeback completed");

        // Read C from HBM into local readback region [48..55].
        dma_transfer(0, c_hbm_base, 48, 8);
        $display("PASS: result read back from HBM");

        // C = [[19,22],[43,50]], row stride = 4.
        read_local_check(48, 19);
        read_local_check(49, 22);
        read_local_check(52, 43);
        read_local_check(53, 50);

        $display("PASS: HBM result C = [[19,22],[43,50]]");
        $display("ALL TPU HBM MATRIX ACCELERATOR TESTS PASSED");
        $finish;
    end

endmodule
