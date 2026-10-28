`timescale 1ns/1ps

module tb_systolic_array_buffered_top;

    localparam N = 2;
    localparam DATA_W = 8;
    localparam ACC_W = 32;

    logic clk = 0;
    logic rst_n = 0;
    logic enable = 0;
    logic clear_acc = 0;
    logic capture_results = 0;

    logic [N*DATA_W-1:0] a_in = '0;
    logic [N*DATA_W-1:0] b_in = '0;

    logic [1:0] result_index = 0;
    logic [ACC_W-1:0] result_data;
    logic result_valid;
    logic [N*N*ACC_W-1:0] live_acc;

    always #5 clk = ~clk;

    assign live_acc = dut.acc_out_internal;

    systolic_array_buffered_top #(
        .N(N), .DATA_W(DATA_W), .ACC_W(ACC_W)
    ) dut (
        .clk(clk), .rst_n(rst_n),
        .enable(enable), .clear_acc(clear_acc),
        .capture_results(capture_results),
        .a_in(a_in), .b_in(b_in),
        .result_index(result_index),
        .result_data(result_data),
        .result_valid(result_valid)
    );

    task automatic tick;
        @(negedge clk);
    endtask

    task automatic check_result(input int idx, input int expected);
        result_index = idx;
        #1;
        if ($signed(result_data) !== expected) begin
            $fatal(1, "FAIL index %0d: got %0d expected %0d",
                   idx, $signed(result_data), expected);
        end
    endtask

    initial begin
        repeat (2) tick();
        rst_n = 1;

        // Clear all accumulators.
        clear_acc = 1;
        tick();
        clear_acc = 0;

        // For a 2x2 systolic array, inject A=[1,2], B=[3,4].
        // Allow the registered operands to propagate across the array.
        enable = 1;
        a_in = {8'd2, 8'd1};
        b_in = {8'd4, 8'd3};

        repeat (4) tick();

        enable = 0;
        a_in = '0;
        b_in = '0;

        // Snapshot the accumulator outputs.
        capture_results = 1;
        tick();
        capture_results = 0;
        #1;

        if (!result_valid)
            $fatal(1, "FAIL: result_valid did not assert");

        // Compare every buffered word against the live accumulator
        // values captured at the same clock edge.
        for (int i = 0; i < N*N; i++) begin
            result_index = i;
            #1;
            if (result_data !== live_acc[i*ACC_W +: ACC_W]) begin
                $fatal(1, "FAIL index %0d: buffer=%0d live=%0d",
                       i, $signed(result_data),
                       $signed(live_acc[i*ACC_W +: ACC_W]));
            end
        end

        $display("PASS: nonzero result buffer test");
        $finish;
    end

endmodule
