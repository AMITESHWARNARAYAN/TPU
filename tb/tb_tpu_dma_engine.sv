`timescale 1ns/1ps

module tb_tpu_dma_engine;

    localparam DATA_W = 32;
    localparam BURST_LEN = 4;
    localparam DEPTH_WORDS = 64;
    localparam ADDR_W = 6;

    logic clk = 0;
    logic rst_n = 0;

    logic start = 0;
    logic to_hbm = 0;
    logic [ADDR_W-1:0] base_addr = 0;
    logic [31:0] word_count = 0;

    logic busy, done, error;

    logic hbm_req, hbm_write;
    logic [ADDR_W-1:0] hbm_addr;
    logic [BURST_LEN*DATA_W-1:0] hbm_wr_data;
    logic [BURST_LEN*DATA_W-1:0] hbm_rd_data;
    logic hbm_busy, hbm_ready, hbm_error;

    logic local_in_valid;
    logic [DATA_W-1:0] local_in_data;
    logic local_in_ready;

    logic local_out_valid;
    logic [DATA_W-1:0] local_out_data;
    logic local_out_ready;

    logic [DATA_W-1:0] source [0:7];
    logic [DATA_W-1:0] received [0:7];

    integer source_index = 0;
    integer received_count = 0;
    integer timeout;
    integer i;

    always #5 clk = ~clk;

    assign local_in_valid = (source_index < 8);
    assign local_in_data = source[source_index];
    assign local_out_ready = 1'b1;

    always @(posedge clk) begin
        if (!rst_n) begin
            source_index <= 0;
            received_count <= 0;
        end else begin
            if (local_in_valid && local_in_ready)
                source_index <= source_index + 1;

            if (local_out_valid && local_out_ready) begin
                if (received_count < 8)
                    received[received_count] <= local_out_data;
                received_count <= received_count + 1;
            end
        end
    end

    hbm2_model #(
        .DATA_W(DATA_W),
        .BURST_LEN(BURST_LEN),
        .DEPTH_WORDS(DEPTH_WORDS),
        .LATENCY_CYCLES(3),
        .ADDR_W(ADDR_W)
    ) u_hbm (
        .clk(clk),
        .rst_n(rst_n),
        .req(hbm_req),
        .write(hbm_write),
        .addr(hbm_addr),
        .wr_data(hbm_wr_data),
        .rd_data(hbm_rd_data),
        .busy(hbm_busy),
        .ready(hbm_ready),
        .error(hbm_error)
    );

    tpu_dma_engine #(
        .DATA_W(DATA_W),
        .BURST_LEN(BURST_LEN),
        .ADDR_W(ADDR_W)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .to_hbm(to_hbm),
        .base_addr(base_addr),
        .word_count(word_count),
        .busy(busy),
        .done(done),
        .error(error),
        .hbm_req(hbm_req),
        .hbm_write(hbm_write),
        .hbm_addr(hbm_addr),
        .hbm_wr_data(hbm_wr_data),
        .hbm_rd_data(hbm_rd_data),
        .hbm_ready(hbm_ready),
        .hbm_error(hbm_error),
        .local_in_valid(local_in_valid),
        .local_in_data(local_in_data),
        .local_in_ready(local_in_ready),
        .local_out_valid(local_out_valid),
        .local_out_data(local_out_data),
        .local_out_ready(local_out_ready)
    );

    task automatic launch(
        input logic direction,
        input logic [ADDR_W-1:0] address,
        input logic [31:0] count
    );
        begin
            @(negedge clk);
            to_hbm = direction;
            base_addr = address;
            word_count = count;
            start = 1;

            @(negedge clk);
            start = 0;
        end
    endtask

    task automatic wait_done;
        begin
            timeout = 0;
            while (!done && !error && timeout < 200) begin
                @(negedge clk);
                timeout = timeout + 1;
            end

            if (timeout >= 200)
                $fatal(1, "DMA timeout");
            if (error)
                $fatal(1, "DMA reported an error");
        end
    endtask

    initial begin
        for (i = 0; i < 8; i++)
            source[i] = 32'hA5000000 + i;

        repeat (3) @(negedge clk);
        rst_n = 1;

        // Local stream -> HBM.
        launch(1'b1, 6'd8, 32'd8);
        wait_done();
        $display("PASS: DMA burst writes");

        // HBM -> local stream.
        source_index = 8;
        received_count = 0;
        launch(1'b0, 6'd8, 32'd8);
        wait_done();

        if (received_count != 8)
            $fatal(1, "Expected 8 output words, received %0d",
                   received_count);

        for (i = 0; i < 8; i++) begin
            if (received[i] !== (32'hA5000000 + i))
                $fatal(1, "DMA data mismatch at %0d: %h",
                       i, received[i]);
        end

        $display("PASS: DMA burst reads and data integrity");

        // Invalid length: not a multiple of four words.
        launch(1'b0, 6'd8, 32'd3);
        @(negedge clk);

        if (!error)
            $fatal(1, "Invalid transfer length was not rejected");

        $display("PASS: invalid transfer length rejected");
        $display("ALL DMA TESTS PASSED");
        $finish;
    end

    initial begin
        #20000;
        $fatal(1, "Testbench watchdog timeout");
    end

endmodule
