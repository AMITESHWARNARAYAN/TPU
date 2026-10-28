`timescale 1ns/1ps

module tb_processing_element;

    logic clk = 0;
    logic rst_n = 0;
    logic enable = 0;
    logic clear_acc = 0;

    logic signed [7:0] a_in, b_in;
    logic signed [7:0] a_out, b_out;
    logic signed [31:0] acc_out;

    always #5 clk = ~clk;

    processing_element dut (
        .clk(clk),
        .rst_n(rst_n),
        .enable(enable),
        .clear_acc(clear_acc),
        .a_in(a_in),
        .b_in(b_in),
        .a_out(a_out),
        .b_out(b_out),
        .acc_out(acc_out)
    );

    task automatic check(
        input logic signed [31:0] expected_acc,
        input logic signed [7:0] expected_a,
        input logic signed [7:0] expected_b,
        input string test_name
    );
        @(posedge clk);
        #1;

        if (acc_out !== expected_acc ||
            a_out !== expected_a ||
            b_out !== expected_b) begin
            $error("%s FAILED: acc=%0d a_out=%0d b_out=%0d",
                   test_name, acc_out, a_out, b_out);
            $fatal(1);
        end

        $display("PASS: %s", test_name);
    endtask

    initial begin
        a_in = 0;
        b_in = 0;

        repeat (2) @(negedge clk);
        rst_n = 1;
        enable = 1;

        // 3*4 = 12; operands advance through the PE.
        @(negedge clk);
        a_in = 3;
        b_in = 4;
        check(12, 3, 4, "First multiply and forward");

        // 12 + (-2*5) = 2.
        @(negedge clk);
        a_in = -2;
        b_in = 5;
        check(2, -2, 5, "Signed accumulation");

        // Clear accumulator while forwarding continues.
        @(negedge clk);
        clear_acc = 1;
        a_in = 7;
        b_in = 2;
        check(0, 7, 2, "Clear and forward");

        @(negedge clk);
        clear_acc = 0;
        a_in = 2;
        b_in = 3;
        check(6, 2, 3, "Accumulate after clear");

        $display("ALL PE TESTS PASSED");
        $finish;
    end

endmodule
