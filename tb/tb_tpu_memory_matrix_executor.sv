`timescale 1ns/1ps

module tb_tpu_memory_matrix_executor;

    localparam N = 2;
    localparam MAX_DIM = 4;
    localparam LOCAL_DEPTH = 256;
    localparam ADDR_W = 8;
    localparam DIM_W = $clog2(MAX_DIM + 1);

    logic clk = 0;
    logic rst_n = 0;

    logic start = 0;
    logic [DIM_W-1:0] M = 2, K = 2, P = 2;
    logic [ADDR_W-1:0] a_base = 0;
    logic [ADDR_W-1:0] b_base = 32;
    logic [ADDR_W-1:0] c_base = 64;

    logic busy, done, error;

    logic [ADDR_W-1:0] mem_rd_addr;
    logic [31:0] mem_rd_data;
    logic mem_wr_en;
    logic [ADDR_W-1:0] mem_wr_addr;
    logic [31:0] mem_wr_data;

    logic [31:0] local_mem [0:LOCAL_DEPTH-1];

    integer i;
    integer cycles;

    always #5 clk = ~clk;

    assign mem_rd_data = local_mem[mem_rd_addr];

    always_ff @(posedge clk) begin
        if (mem_wr_en)
            local_mem[mem_wr_addr] <= mem_wr_data;
    end

    tpu_memory_matrix_executor #(
        .N(N),
        .DATA_W(8),
        .ACC_W(32),
        .MAX_DIM(MAX_DIM),
        .LOCAL_DEPTH(LOCAL_DEPTH)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .M(M),
        .K(K),
        .P(P),
        .a_base(a_base),
        .b_base(b_base),
        .c_base(c_base),
        .busy(busy),
        .done(done),
        .error(error),
        .mem_rd_addr(mem_rd_addr),
        .mem_rd_data(mem_rd_data),
        .mem_wr_en(mem_wr_en),
        .mem_wr_addr(mem_wr_addr),
        .mem_wr_data(mem_wr_data)
    );

    initial begin
        $dumpfile("sim/tb_tpu_memory_matrix_executor.vcd");
        $dumpvars(0, tb_tpu_memory_matrix_executor);

        for (i = 0; i < LOCAL_DEPTH; i = i + 1)
            local_mem[i] = 0;

        // A = [1 2; 3 4], row stride MAX_DIM=4.
        local_mem[0] = 1;
        local_mem[1] = 2;
        local_mem[4] = 3;
        local_mem[5] = 4;

        // B = [5 6; 7 8], row stride MAX_DIM=4.
        local_mem[32] = 5;
        local_mem[33] = 6;
        local_mem[36] = 7;
        local_mem[37] = 8;

        repeat (4) @(negedge clk);
        rst_n = 1;

        @(negedge clk);
        start = 1;
        @(negedge clk);
        start = 0;

        cycles = 0;
        while (!done && cycles < 1000) begin
            @(negedge clk);
            cycles = cycles + 1;
        end

        if (!done) begin
            $display("FAIL: matrix operation timed out");
            $finish;
        end

        if (error) begin
            $display("FAIL: executor reported an error");
            $finish;
        end

        #1;
        if (local_mem[64] !== 19 ||
            local_mem[65] !== 22 ||
            local_mem[68] !== 43 ||
            local_mem[69] !== 50) begin
            $display("FAIL: incorrect C matrix");
            $display("C00=%0d C01=%0d", local_mem[64], local_mem[65]);
            $display("C10=%0d C11=%0d", local_mem[68], local_mem[69]);
            $finish;
        end

        $display("PASS: C = [[19,22],[43,50]]");
        $display("ALL MEMORY MATRIX EXECUTOR TESTS PASSED");
        $finish;
    end

endmodule
