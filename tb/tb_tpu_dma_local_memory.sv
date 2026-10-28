`timescale 1ns/1ps

module tb_tpu_dma_local_memory;

    localparam DATA_W = 32;
    localparam LOCAL_DEPTH = 256;
    localparam BURST_LEN = 4;

    logic clk = 0;
    logic rst_n = 0;

    logic cmd_start = 0;
    logic cmd_to_hbm = 0;
    logic [15:0] hbm_base_addr = 0;
    logic [7:0] local_base_addr = 0;
    logic [31:0] word_count = 0;

    logic busy, done, error;

    logic local_wr_en = 0;
    logic [7:0] local_wr_addr = 0;
    logic [31:0] local_wr_data = 0;
    logic [7:0] local_rd_addr = 0;
    logic [31:0] local_rd_data;

    integer i;
    integer timeout_count;
    logic failed = 0;

    always #5 clk = ~clk;

    tpu_dma_local_memory #(
        .DATA_W(DATA_W),
        .LOCAL_DEPTH(LOCAL_DEPTH),
        .BURST_LEN(BURST_LEN),
        .HBM_ADDR_W(16)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .cmd_start(cmd_start),
        .cmd_to_hbm(cmd_to_hbm),
        .hbm_base_addr(hbm_base_addr),
        .local_base_addr(local_base_addr),
        .word_count(word_count),
        .busy(busy),
        .done(done),
        .error(error),
        .local_wr_en(local_wr_en),
        .local_wr_addr(local_wr_addr),
        .local_wr_data(local_wr_data),

        .exec_wr_en(1'b0),
        .exec_wr_addr('0),
        .exec_wr_data('0),
        .local_rd_addr(local_rd_addr),
        .local_rd_data(local_rd_data)
    );

    task automatic write_local(
        input logic [7:0] addr,
        input logic [31:0] data
    );
        begin
            @(negedge clk);
            local_wr_en = 1;
            local_wr_addr = addr;
            local_wr_data = data;
            @(negedge clk);
            local_wr_en = 0;
        end
    endtask

    task automatic launch_transfer(input logic direction);
        begin
            @(negedge clk);
            cmd_to_hbm = direction;
            cmd_start = 1;
            @(negedge clk);
            cmd_start = 0;
        end
    endtask

    task automatic wait_transfer;
        begin
            timeout_count = 0;
            while (!done && !error && timeout_count < 5000) begin
                @(negedge clk);
                timeout_count = timeout_count + 1;
            end

            if (timeout_count >= 5000) begin
                $display("FAIL: transfer timed out");
                failed = 1;
                $finish;
            end

            if (error) begin
                $display("FAIL: transfer reported error");
                failed = 1;
                $finish;
            end

            @(negedge clk);
        end
    endtask

    initial begin
        $dumpfile("sim/tb_tpu_dma_local_memory.vcd");
        $dumpvars(0, tb_tpu_dma_local_memory);

        repeat (4) @(negedge clk);
        rst_n = 1;

        // Preload eight known words into local memory.
        for (i = 0; i < 8; i = i + 1)
            write_local(8'(16 + i), 32'hA5000000 + i);

        // Transfer local memory -> HBM.
        hbm_base_addr = 100;
        local_base_addr = 16;
        word_count = 8;

        launch_transfer(1'b1);
        wait_transfer();

        $display("PASS: local-to-HBM transfer completed");

        // Clear the local locations to prove data is read back from HBM.
        for (i = 0; i < 8; i = i + 1)
            write_local(8'(16 + i), 32'h0);

        // Transfer HBM -> local memory.
        launch_transfer(1'b0);
        wait_transfer();

        $display("PASS: HBM-to-local transfer completed");

        // Verify every returned word.
        for (i = 0; i < 8; i = i + 1) begin
            @(negedge clk);
            local_rd_addr = 8'(16 + i);
            #1;
            if (local_rd_data !== (32'hA5000000 + i)) begin
                $display(
                    "FAIL: local[%0d] expected %h, got %h",
                    16 + i, 32'hA5000000 + i, local_rd_data
                );
                failed = 1;
            end
        end

        if (!failed)
            $display("PASS: all eight words survived the HBM round trip");

        // Invalid transfer length must be rejected.
        @(negedge clk);
        word_count = 5;
        launch_transfer(1'b1);

        timeout_count = 0;
        while (!done && !error && timeout_count < 20) begin
            @(negedge clk);
            timeout_count = timeout_count + 1;
        end

        if (error)
            $display("PASS: invalid transfer length rejected");
        else begin
            $display("FAIL: invalid transfer length was not rejected");
            failed = 1;
        end

        if (failed)
            $display("TPU DMA LOCAL MEMORY TEST FAILED");
        else
            $display("ALL TPU DMA LOCAL MEMORY TESTS PASSED");

        $finish;
    end

endmodule
