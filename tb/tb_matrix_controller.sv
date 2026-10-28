`timescale 1ns/1ps

module tb_matrix_controller;

    localparam int N = 2;
    localparam int MAX_DIM = 4;
    localparam int DATA_W = 8;
    localparam int ACC_W = 32;
    localparam int DIM_W = $clog2(MAX_DIM+1);

    logic clk = 0;
    logic rst_n = 0;

    logic host_wr_en = 0;
    logic host_wr_operand = 0;
    logic [DIM_W-1:0] host_wr_row = 0;
    logic [DIM_W-1:0] host_wr_col = 0;
    logic signed [DATA_W-1:0] host_wr_data = 0;

    logic start = 0;
    logic [DIM_W-1:0] M = 0, K = 0, P = 0;

    logic busy, done, error;

    logic host_rd_en = 0;
    logic [DIM_W-1:0] host_rd_row = 0;
    logic [DIM_W-1:0] host_rd_col = 0;
    logic signed [ACC_W-1:0] host_rd_data;

    always #5 clk = ~clk;

    matrix_controller #(
        .N(N),
        .MAX_DIM(MAX_DIM),
        .DATA_W(DATA_W),
        .ACC_W(ACC_W)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),

        .host_wr_en(host_wr_en),
        .host_wr_operand(host_wr_operand),
        .host_wr_row(host_wr_row),
        .host_wr_col(host_wr_col),
        .host_wr_data(host_wr_data),

        .start(start),
        .M(M),
        .K(K),
        .P(P),

        .busy(busy),
        .done(done),
        .error(error),

        .host_rd_en(host_rd_en),
        .host_rd_row(host_rd_row),
        .host_rd_col(host_rd_col),
        .host_rd_data(host_rd_data)
    );

    task automatic write_matrix_element(
        input logic operand,
        input integer row,
        input integer col,
        input integer value
    );
        @(negedge clk);
        host_wr_en = 1;
        host_wr_operand = operand;
        host_wr_row = row;
        host_wr_col = col;
        host_wr_data = value;

        @(negedge clk);
        host_wr_en = 0;
    endtask

    task automatic check_result(
        input integer row,
        input integer col,
        input integer expected
    );
        @(negedge clk);
        host_rd_en = 1;
        host_rd_row = row;
        host_rd_col = col;

        @(posedge clk);
        #1;

        if ($signed(host_rd_data) !== expected)
            $fatal(1,
                "FAIL C[%0d][%0d]: expected %0d, got %0d",
                row, col, expected, $signed(host_rd_data));

        $display("PASS C[%0d][%0d] = %0d",
                 row, col, $signed(host_rd_data));

        @(negedge clk);
        host_rd_en = 0;
    endtask

    initial begin
        repeat (2) @(negedge clk);
        rst_n = 1;

        // A = [1 2; 3 4]
        write_matrix_element(0, 0, 0, 1);
        write_matrix_element(0, 0, 1, 2);
        write_matrix_element(0, 1, 0, 3);
        write_matrix_element(0, 1, 1, 4);

        // B = [5 6; 7 8]
        write_matrix_element(1, 0, 0, 5);
        write_matrix_element(1, 0, 1, 6);
        write_matrix_element(1, 1, 0, 7);
        write_matrix_element(1, 1, 1, 8);

        @(negedge clk);
        M = 2;
        K = 2;
        P = 2;
        start = 1;

        @(negedge clk);
        start = 0;

        fork
            begin
                wait(done);
                if (error)
                    $fatal(1, "Controller reported an error");
                $display("Controller completed successfully");
            end
            begin
                repeat (300) @(negedge clk);
                $fatal(1, "Timeout waiting for matrix operation");
            end
        join_any
        disable fork;

        check_result(0, 0, 19);
        check_result(0, 1, 22);
        check_result(1, 0, 43);
        check_result(1, 1, 50);

        $display("ALL MATRIX CONTROLLER TESTS PASSED");
        $finish;
    end

endmodule
