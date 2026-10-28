`timescale 1ns/1ps

module tb_mac_unit;

    logic clk = 0;
    logic rst_n = 0;
    logic enable = 0;
    logic clear_acc = 0;

    logic signed [7:0] a, b;
    logic signed [31:0] acc;

    always #5 clk = ~clk;

    mac_unit dut (
        .clk(clk),
        .rst_n(rst_n),
        .enable(enable),
        .clear_acc(clear_acc),
        .a(a),
        .b(b),
        .acc(acc)
    );

    task automatic check(
        input logic signed [31:0] expected,
        input string test_name
    );
        @(posedge clk);
        #1;
        if (acc !== expected) begin
            $error("%s FAILED: expected %0d, got %0d",
                   test_name, expected, acc);
            $fatal(1);
        end
        $display("PASS: %s = %0d", test_name, acc);
    endtask

    initial begin
        a = 0;
        b = 0;

        // Reset.
        repeat (2) @(negedge clk);
        rst_n = 1;

        // First MAC: 3*4 = 12.
        a = 3;
        b = 4;
        enable = 1;
        check(12, "First MAC");

        // Second MAC: 12 + (5*2) = 22.
        @(negedge clk);
        a = 5;
        b = 2;
        check(22, "Accumulation");

        // Signed multiplication: 22 + (-3*4) = 10.
        @(negedge clk);
        a = -3;
        b = 4;
        check(10, "Signed multiplication");

        // Clear the accumulator.
        @(negedge clk);
        clear_acc = 1;
        check(0, "Accumulator clear");

        @(negedge clk);
        clear_acc = 0;
        a = -2;
        b = -5;
        check(10, "Negative times negative");

        $display("ALL MAC TESTS PASSED");
        $finish;
    end

endmodule
