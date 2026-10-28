`timescale 1ns/1ps

module tb_tpu_v4_top;

    logic clk = 0;
    logic rst_n = 0;

    logic host_req = 0;
    logic host_wr = 0;
    logic [31:0] host_addr = 0;
    logic [31:0] host_wdata = 0;
    logic [31:0] host_rdata;
    logic host_ready;

    integer i;
    integer cycles;
    logic [31:0] value;

    always #5 clk = ~clk;

    tpu_v4_top #(
        .MXU_N(2),
        .MAX_DIM(4),
        .DATA_W(8),
        .ACC_W(32)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .host_req(host_req),
        .host_wr(host_wr),
        .host_addr(host_addr),
        .host_wdata(host_wdata),
        .host_rdata(host_rdata),
        .host_ready(host_ready)
    );

    task automatic write_reg(
        input logic [31:0] address,
        input logic [31:0] data
    );
        integer timeout;
        begin
            @(negedge clk);
            host_req = 1;
            host_wr = 1;
            host_addr = address;
            host_wdata = data;

            timeout = 0;
            do begin
                @(posedge clk);
                #1;
                timeout = timeout + 1;
                if (timeout > 10)
                    $fatal(1, "Write timeout at address %h", address);
            end while (!host_ready);

            @(negedge clk);
            host_req = 0;
            host_wr = 0;
        end
    endtask

    task automatic read_reg(
        input logic [31:0] address,
        output logic [31:0] data
    );
        integer timeout;
        begin
            @(negedge clk);
            host_req = 1;
            host_wr = 0;
            host_addr = address;

            timeout = 0;
            do begin
                @(posedge clk);
                #1;
                timeout = timeout + 1;
                if (timeout > 10)
                    $fatal(1, "Read timeout at address %h", address);
            end while (!host_ready);

            data = host_rdata;

            @(negedge clk);
            host_req = 0;
        end
    endtask

    task automatic write_element(
        input logic select_b,
        input integer index,
        input logic [7:0] data
    );
        logic [31:0] encoded_index;
        begin
            encoded_index = index;
            if (select_b)
                encoded_index[31] = 1'b1;

            write_reg(32'h18, encoded_index);
            write_reg(32'h14, {24'b0, data});
        end
    endtask

    initial begin
        repeat (4) @(negedge clk);
        rst_n = 1;

        // A is 2x2: [1 2; 3 4]
        write_reg(32'h08, 2); // M
        write_reg(32'h0C, 2); // K
        write_reg(32'h10, 2); // P

        write_element(0, 0, 8'd1);
        write_element(0, 1, 8'd2);
        write_element(0, 4, 8'd3);
        write_element(0, 5, 8'd4);

        // B is 2x2: [5 6; 7 8]
        write_element(1, 0, 8'd5);
        write_element(1, 1, 8'd6);
        write_element(1, 4, 8'd7);
        write_element(1, 5, 8'd8);

        $display("Matrices loaded through host bus.");

        // Start computation.
        write_reg(32'h00, 1);
        $display("Computation started.");

        // Poll status bit 1 (done); bit 0 is busy.
        cycles = 0;
        value = 0;

        while (!value[1] && cycles < 2000) begin
            read_reg(32'h04, value);
            cycles = cycles + 1;
        end

        if (!value[1])
            $fatal(1, "Timeout waiting for computation; status=%h", value);

        if (value[2])
            $fatal(1, "Controller reported an error; status=%h", value);

        $display("Controller completed after %0d status polls.", cycles);

        // Read all four outputs using RESULT_INDEX and RESULT_DATA.
        for (i = 0; i < 4; i = i + 1) begin
            write_reg(32'h1C, (i / 2) * 4 + (i % 2));
            read_reg(32'h20, value);
            $display("C[%0d,%0d] = %0d",
                     i / 2, i % 2, $signed(value));

            case (i)
                0: if ($signed(value) !== 32'sd19)
                       $fatal(1, "C[0,0] mismatch");
                1: if ($signed(value) !== 32'sd22)
                       $fatal(1, "C[0,1] mismatch");
                2: if ($signed(value) !== 32'sd43)
                       $fatal(1, "C[1,0] mismatch");
                3: if ($signed(value) !== 32'sd50)
                       $fatal(1, "C[1,1] mismatch");
            endcase
        end

        $display("ALL END-TO-END TPU TESTS PASSED");
        $finish;
    end

    initial begin
        #200000;
        $fatal(1, "Global testbench timeout");
    end

endmodule
