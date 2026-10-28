`timescale 1ns/1ps

module tb_mxu_tile_engine;

    localparam int N = 2;
    localparam int DATA_W = 8;
    localparam int ACC_W = 32;

    logic clk = 0;
    logic rst_n = 0;
    logic wr_en = 0;
    logic wr_operand = 0;
    logic [0:0] wr_row, wr_col;
    logic signed [7:0] wr_data;

    logic start = 0;
    logic [1:0] k_len = 2;
    logic first_k = 1;

    logic busy, done, error;
    logic [N*N*ACC_W-1:0] c_out;

    always #5 clk = ~clk;

    mxu_tile_engine #(
        .N(N),
        .DATA_W(DATA_W),
        .ACC_W(ACC_W)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .wr_en(wr_en),
        .wr_operand(wr_operand),
        .wr_row(wr_row),
        .wr_col(wr_col),
        .wr_data(wr_data),
        .start(start),
        .k_len(k_len),
        .first_k(first_k),
        .busy(busy),
        .done(done),
        .error(error),
        .c_out(c_out)
    );

    task automatic write_value(
        input logic operand,
        input logic [0:0] row,
        input logic [0:0] col,
        input logic signed [7:0] value
    );
        @(negedge clk);
        wr_en = 1;
        wr_operand = operand;
        wr_row = row;
        wr_col = col;
        wr_data = value;
        @(negedge clk);
        wr_en = 0;
    endtask

    initial begin
        wr_row = 0;
        wr_col = 0;
        wr_data = 0;

        repeat (2) @(negedge clk);
        rst_n = 1;

        // A = [1 2; 3 4]
        write_value(0, 0, 0, 1);
        write_value(0, 0, 1, 2);
        write_value(0, 1, 0, 3);
        write_value(0, 1, 1, 4);

        // B = [5 6; 7 8]
        write_value(1, 0, 0, 5);
        write_value(1, 0, 1, 6);
        write_value(1, 1, 0, 7);
        write_value(1, 1, 1, 8);

        @(negedge clk);
        start = 1;
        @(negedge clk);
        start = 0;

        wait(done);
        #1;

        if (error)
            $fatal(1, "Unexpected controller error");

        if ($signed(c_out[0*ACC_W +: ACC_W]) !== 19 ||
            $signed(c_out[1*ACC_W +: ACC_W]) !== 22 ||
            $signed(c_out[2*ACC_W +: ACC_W]) !== 43 ||
            $signed(c_out[3*ACC_W +: ACC_W]) !== 50)
            $fatal(1, "MXU tile result mismatch");

        $display("PASS: MXU tile result = [19, 22; 43, 50]");
        $display("ALL MXU TILE ENGINE TESTS PASSED");
        $finish;
    end

    initial begin
        repeat (200) @(negedge clk);
        $fatal(1, "Timeout waiting for tile completion");
    end

endmodule
