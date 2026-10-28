`timescale 1ns/1ps

module tb_systolic_array;

    localparam int N = 2;
    localparam int DATA_W = 8;
    localparam int ACC_W = 32;

    logic clk = 0;
    logic rst_n = 0;
    logic enable = 1;
    logic clear_acc = 0;

    logic [N*DATA_W-1:0] a_in;
    logic [N*DATA_W-1:0] b_in;
    logic [N*N*ACC_W-1:0] acc_out;

    integer A [0:N-1][0:N-1];
    integer B [0:N-1][0:N-1];
    integer expected [0:N-1][0:N-1];

    always #5 clk = ~clk;

    systolic_array #(
        .N(N),
        .DATA_W(DATA_W),
        .ACC_W(ACC_W)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .enable(enable),
        .clear_acc(clear_acc),
        .a_in(a_in),
        .b_in(b_in),
        .acc_out(acc_out)
    );

    initial begin
        a_in = '0;
        b_in = '0;

        // A = [1 2; 3 4]
        A[0][0] = 1; A[0][1] = 2;
        A[1][0] = 3; A[1][1] = 4;

        // B = [5 6; 7 8]
        B[0][0] = 5; B[0][1] = 6;
        B[1][0] = 7; B[1][1] = 8;

        expected[0][0] = 19;
        expected[0][1] = 22;
        expected[1][0] = 43;
        expected[1][1] = 50;

        // Reset all PEs.
        repeat (2) @(negedge clk);
        rst_n = 1;

        // Allow reset to propagate before feeding data.
        @(negedge clk);

        // Skew A by row and B by column so matching
        // operands arrive at each PE on the same cycle.
        for (integer t = 0; t < 2*N-1; t = t+1) begin
            for (integer i = 0; i < N; i = i+1) begin
                if ((t >= i) && ((t-i) < N))
                    a_in[i*DATA_W +: DATA_W] =
                        A[i][t-i];
                else
                    a_in[i*DATA_W +: DATA_W] = '0;
            end

            for (integer j = 0; j < N; j = j+1) begin
                if ((t >= j) && ((t-j) < N))
                    b_in[j*DATA_W +: DATA_W] =
                        B[t-j][j];
                else
                    b_in[j*DATA_W +: DATA_W] = '0;
            end

            @(negedge clk);
        end

        // Drain the pipeline.
        a_in = '0;
        b_in = '0;
        repeat (N+2) @(negedge clk);

        for (integer i = 0; i < N; i = i+1) begin
            for (integer j = 0; j < N; j = j+1) begin
                if ($signed(
                    acc_out[(i*N+j)*ACC_W +: ACC_W]
                ) !== expected[i][j]) begin
                    $error(
                        "FAIL C[%0d][%0d]: expected %0d, got %0d",
                        i, j, expected[i][j],
                        $signed(acc_out[(i*N+j)*ACC_W +: ACC_W])
                    );
                    $fatal(1);
                end

                $display(
                    "PASS C[%0d][%0d] = %0d",
                    i, j,
                    $signed(acc_out[(i*N+j)*ACC_W +: ACC_W])
                );
            end
        end

        $display("ALL SYSTOLIC ARRAY TESTS PASSED");
        $finish;
    end

endmodule
