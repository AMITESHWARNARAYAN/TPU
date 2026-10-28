`timescale 1ns/1ps

module tb_tpu_memory_matrix_executor_tiled;

    localparam N = 2;
    localparam MAX_DIM = 4;
    localparam LOCAL_DEPTH = 256;
    localparam ADDR_W = 8;
    localparam DIM_W = $clog2(MAX_DIM + 1);

    logic clk = 0;
    logic rst_n = 0;
    logic start = 0;

    logic [DIM_W-1:0] M = 3, K = 3, P = 3;
    logic [ADDR_W-1:0] a_base = 0, b_base = 32, c_base = 64;

    logic busy, done, error;
    logic [ADDR_W-1:0] mem_rd_addr, mem_wr_addr;
    logic [31:0] mem_rd_data, mem_wr_data;
    logic mem_wr_en;

    logic [31:0] mem [0:LOCAL_DEPTH-1];
    integer i, cycles;
    integer expected;

    always #5 clk = ~clk;

    assign mem_rd_data = mem[mem_rd_addr];

    always_ff @(posedge clk)
        if (mem_wr_en)
            mem[mem_wr_addr] <= mem_wr_data;

    tpu_memory_matrix_executor #(
        .N(N),
        .DATA_W(8),
        .ACC_W(32),
        .MAX_DIM(MAX_DIM),
        .LOCAL_DEPTH(LOCAL_DEPTH)
    ) dut (
        .clk(clk), .rst_n(rst_n),
        .start(start), .M(M), .K(K), .P(P),
        .a_base(a_base), .b_base(b_base), .c_base(c_base),
        .busy(busy), .done(done), .error(error),
        .mem_rd_addr(mem_rd_addr), .mem_rd_data(mem_rd_data),
        .mem_wr_en(mem_wr_en), .mem_wr_addr(mem_wr_addr),
        .mem_wr_data(mem_wr_data)
    );

    function automatic integer a_value(input integer r, input integer c);
        a_value = r * 3 + c + 1;
    endfunction

    function automatic integer b_value(input integer r, input integer c);
        b_value = r + c + 2;
    endfunction

    initial begin
        $dumpfile("sim/tb_tpu_memory_matrix_executor_tiled.vcd");
        $dumpvars(0, tb_tpu_memory_matrix_executor_tiled);

        for (i = 0; i < LOCAL_DEPTH; i = i + 1)
            mem[i] = 0;

        // Load 3x3 matrices with MAX_DIM=4 row stride.
        for (integer r = 0; r < 3; r = r + 1) begin
            for (integer c = 0; c < 3; c = c + 1) begin
                mem[r*MAX_DIM+c] = a_value(r,c);
                mem[32+r*MAX_DIM+c] = b_value(r,c);
            end
        end

        repeat (4) @(negedge clk);
        rst_n = 1;

        @(negedge clk);
        start = 1;
        @(negedge clk);
        start = 0;

        cycles = 0;
        while (!done && cycles < 5000) begin
            @(negedge clk);
            cycles = cycles + 1;
        end

        if (!done) begin
            $display("FAIL: tiled matrix operation timed out");
            $finish;
        end

        if (error) begin
            $display("FAIL: executor reported an error");
            $finish;
        end

        // Compare all nine C elements against an independent reference.
        for (integer r = 0; r < 3; r = r + 1) begin
            for (integer c = 0; c < 3; c = c + 1) begin
                expected = 0;
                for (integer k = 0; k < 3; k = k + 1)
                    expected = expected + a_value(r,k) * b_value(k,c);

                if (mem[64+r*MAX_DIM+c] !== expected) begin
                    $display(
                        "FAIL C[%0d,%0d]: expected %0d, got %0d",
                        r, c, expected, mem[64+r*MAX_DIM+c]
                    );
                    $finish;
                end
            end
        end

        $display("PASS: all 9 outputs match reference multiplication");
        $display("ALL TILED MATRIX TESTS PASSED");
        $finish;
    end

endmodule
