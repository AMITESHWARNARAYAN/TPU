`timescale 1ns/1ps

module tb_scratchpad_ram;

    localparam int DATA_W = 32;
    localparam int ADDR_W = 4;
    localparam int DEPTH  = 16;

    logic clk = 0;
    logic wr_en = 0;
    logic rd_en = 0;

    logic [ADDR_W-1:0] wr_addr, rd_addr;
    logic [DATA_W-1:0] wr_data, rd_data;

    always #5 clk = ~clk;

    scratchpad_ram #(
        .DATA_W(DATA_W),
        .ADDR_W(ADDR_W),
        .DEPTH(DEPTH)
    ) dut (
        .clk(clk),
        .wr_en(wr_en),
        .wr_addr(wr_addr),
        .wr_data(wr_data),
        .rd_en(rd_en),
        .rd_addr(rd_addr),
        .rd_data(rd_data)
    );

    task automatic write_word(
        input logic [ADDR_W-1:0] address,
        input logic [DATA_W-1:0] value
    );
        @(negedge clk);
        wr_en = 1;
        wr_addr = address;
        wr_data = value;

        @(negedge clk);
        wr_en = 0;
    endtask

    task automatic check_word(
        input logic [ADDR_W-1:0] address,
        input logic [DATA_W-1:0] expected
    );
        @(negedge clk);
        rd_en = 1;
        rd_addr = address;

        @(posedge clk);
        #1;

        if (rd_data !== expected) begin
            $fatal(1,
                "FAIL: address=%0d expected=%h actual=%h",
                address, expected, rd_data);
        end

        $display("PASS: address=%0d data=%h", address, rd_data);

        @(negedge clk);
        rd_en = 0;
    endtask

    initial begin
        wr_addr = 0;
        wr_data = 0;
        rd_addr = 0;

        write_word(3, 32'h12345678);
        write_word(7, 32'hDEADBEEF);
        write_word(12, 32'hCAFEBABE);

        check_word(3, 32'h12345678);
        check_word(7, 32'hDEADBEEF);
        check_word(12, 32'hCAFEBABE);

        $display("ALL SCRATCHPAD RAM TESTS PASSED");
        $finish;
    end

endmodule
