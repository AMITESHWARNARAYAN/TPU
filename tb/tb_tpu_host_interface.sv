`timescale 1ns/1ps

module tb_tpu_host_interface;

    localparam MAX_DIM = 4;
    localparam DIM_W   = $clog2(MAX_DIM + 1);
    localparam ACC_W   = 32;

    logic clk = 0;
    logic rst_n = 0;

    logic req, wr;
    logic [31:0] addr, wdata, rdata;
    logic ready;

    logic busy, done, error;
    logic start;
    logic [DIM_W-1:0] matrix_m, matrix_k, matrix_n;

    logic operand_wr_en, operand_select;
    logic [DIM_W-1:0] operand_row, operand_col;
    logic signed [7:0] operand_data;

    logic result_rd_en;
    logic [DIM_W-1:0] result_row, result_col;
    logic signed [ACC_W-1:0] result_data;

    always #5 clk = ~clk;

    tpu_host_interface #(
        .MAX_DIM(MAX_DIM),
        .DATA_W(8),
        .ACC_W(ACC_W)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .req(req),
        .wr(wr),
        .addr(addr),
        .wdata(wdata),
        .rdata(rdata),
        .ready(ready),
        .busy(busy),
        .done(done),
        .error(error),
        .start(start),
        .matrix_m(matrix_m),
        .matrix_k(matrix_k),
        .matrix_n(matrix_n),
        .operand_wr_en(operand_wr_en),
        .operand_select(operand_select),
        .operand_row(operand_row),
        .operand_col(operand_col),
        .operand_data(operand_data),
        .result_rd_en(result_rd_en),
        .result_row(result_row),
        .result_col(result_col),
        .result_data(result_data)
    );

    // Simulate a synchronous result memory.
    always @(posedge clk) begin
        if (!rst_n)
            result_data <= 0;
        else if (result_rd_en)
            result_data <= 100 + result_row * 10 + result_col;
    end

    task automatic write_reg(
        input logic [31:0] address,
        input logic [31:0] value
    );
        begin
            @(negedge clk);
            req = 1;
            wr = 1;
            addr = address;
            wdata = value;

            @(posedge clk);
            #1;
            if (!ready)
                $fatal(1, "Write not acknowledged at address %h", address);

            @(negedge clk);
            req = 0;
            wr = 0;
            #1;
        end
    endtask

    task automatic read_reg(
        input logic [31:0] address,
        output logic [31:0] value
    );
        integer cycles;
        begin
            @(negedge clk);
            req = 1;
            wr = 0;
            addr = address;

            cycles = 0;
            do begin
                @(posedge clk);
                #1;
                cycles = cycles + 1;
                if (cycles > 6)
                    $fatal(1, "Read timeout at address %h", address);
            end while (!ready);

            value = rdata;

            @(negedge clk);
            req = 0;
            #1;
        end
    endtask

    logic [31:0] read_value;

    initial begin
        req = 0;
        wr = 0;
        addr = 0;
        wdata = 0;
        busy = 0;
        done = 0;
        error = 0;
        result_data = 0;

        repeat (3) @(negedge clk);
        rst_n = 1;

        // 1. Configure matrix dimensions.
        write_reg(32'h08, 3);
        write_reg(32'h0C, 2);
        write_reg(32'h10, 4);

        if (matrix_m != 3 || matrix_k != 2 || matrix_n != 4)
            $fatal(1, "Matrix dimension register test failed");

        $display("PASS: matrix dimension registers");

        // 2. Write an element of operand B.
        // Bit 31 selects B; linear index 1 means row 0, column 1.
        write_reg(32'h18, 32'h80000001);
        write_reg(32'h14, 32'h000000FE); // signed -2

        if (!operand_select || operand_row != 0 ||
            operand_col != 1 || operand_data != -2)
            $fatal(1, "Operand address/data test failed");

        if (!operand_wr_en)
            $fatal(1, "Operand write enable was not asserted");

        $display("PASS: operand selection, indexing and data");

        // 3. Start should pulse for one clock.
        // Verify the start pulse on the actual active clock edge.
        @(negedge clk);
        req = 1;
        wr = 1;
        addr = 32'h00;
        wdata = 1;

        @(posedge clk);
        #1;
        if (!start)
            $fatal(1, "Start pulse was not generated");

        @(negedge clk);
        req = 0;
        wr = 0;

        @(posedge clk);
        #1;
        if (start)
            $fatal(1, "Start was not a one-cycle pulse");

        // Start pulse has now been verified.
        @(negedge clk);
        req = 1;
        wr = 1;
        addr = 32'h00;
        wdata = 1;

        @(posedge clk);
        #1;
        if (!start)
            $fatal(1, "Start pulse was not generated");

        @(negedge clk);
        req = 0;
        wr = 0;

        @(posedge clk);
        #1;
        if (start)
            $fatal(1, "Start was not a one-cycle pulse");

        $display("PASS: one-cycle start pulse");

        // 4. Read status: {reserved, error, done, busy}.
        busy = 1;
        done = 1;
        error = 0;

        read_reg(32'h04, read_value);

        if (read_value[2:0] !== 3'b011)
            $fatal(1, "Status register mismatch: %h", read_value);

        $display("PASS: status register");

        // 5. Read result index 6: row 1, column 2.
        write_reg(32'h1C, 6);
        read_reg(32'h20, read_value);

        if (read_value !== 32'd112)
            $fatal(1, "Result read mismatch: expected 112, got %0d",
                   read_value);

        $display("PASS: synchronous result read and latency");
        $display("ALL HOST INTERFACE TESTS PASSED");

        $finish;
    end

    initial begin
        #10000;
        $fatal(1, "Testbench watchdog timeout");
    end

endmodule
