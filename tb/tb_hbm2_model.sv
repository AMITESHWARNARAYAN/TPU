`timescale 1ns/1ps

module tb_hbm2_model;

    localparam DATA_W = 32;
    localparam BURST_LEN = 4;
    localparam DEPTH_WORDS = 64;

    logic clk = 0;
    logic rst_n = 0;

    logic req = 0;
    logic write = 0;
    logic [5:0] addr = 0;
    logic [BURST_LEN*DATA_W-1:0] wr_data = '0;

    logic [BURST_LEN*DATA_W-1:0] rd_data;
    logic busy, ready, error;

    always #5 clk = ~clk;

    hbm2_model #(
        .DATA_W(DATA_W),
        .BURST_LEN(BURST_LEN),
        .DEPTH_WORDS(DEPTH_WORDS),
        .LATENCY_CYCLES(3)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .req(req),
        .write(write),
        .addr(addr),
        .wr_data(wr_data),
        .rd_data(rd_data),
        .busy(busy),
        .ready(ready),
        .error(error)
    );

    task automatic transact(
        input logic do_write,
        input logic [5:0] start_addr,
        input logic [BURST_LEN*DATA_W-1:0] data_in,
        output logic [BURST_LEN*DATA_W-1:0] data_out,
        output logic failed
    );
        integer timeout;
        begin
            @(negedge clk);
            req = 1;
            write = do_write;
            addr = start_addr;
            wr_data = data_in;

            // Request is accepted at this clock edge.
            @(posedge clk);
            #1;

            @(negedge clk);
            req = 0;

            timeout = 0;
            while (!ready && timeout < 20) begin
                @(posedge clk);
                #1;
                timeout = timeout + 1;
            end

            if (!ready)
                $fatal(1, "HBM model response timeout");

            data_out = rd_data;
            failed = error;

            @(negedge clk);
        end
    endtask

    logic [127:0] returned_data;
    logic failed;

    initial begin
        repeat (3) @(negedge clk);
        rst_n = 1;

        // Word 10 = 0x11, 11 = 0x22, 12 = 0x33, 13 = 0x44.
        transact(
            1'b1,
            6'd10,
            {32'h44, 32'h33, 32'h22, 32'h11},
            returned_data,
            failed
        );

        if (failed)
            $fatal(1, "Valid burst write reported an error");

        $display("PASS: burst write");

        transact(
            1'b0,
            6'd10,
            '0,
            returned_data,
            failed
        );

        if (failed)
            $fatal(1, "Valid burst read reported an error");

        if (returned_data !== {32'h44, 32'h33, 32'h22, 32'h11})
            $fatal(1, "Burst data mismatch: %h", returned_data);

        $display("PASS: burst read and data integrity");

        // Address 62 cannot fit a four-word burst in 64 words.
        transact(1'b0, 6'd62, '0, returned_data, failed);

        if (!failed)
            $fatal(1, "Out-of-range burst was not rejected");

        $display("PASS: out-of-range access rejected");
        $display("ALL HBM MODEL TESTS PASSED");

        $finish;
    end

    initial begin
        #10000;
        $fatal(1, "Testbench watchdog timeout");
    end

endmodule
