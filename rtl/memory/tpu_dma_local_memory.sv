`timescale 1ns/1ps

module tpu_dma_local_memory #(
    parameter int DATA_W = 32,
    parameter int BURST_LEN = 4,
    parameter int HBM_ADDR_W = 16,
    parameter int LOCAL_DEPTH = 4096,
    parameter int LOCAL_ADDR_W =
        (LOCAL_DEPTH <= 1) ? 1 : $clog2(LOCAL_DEPTH),
    parameter int LEN_W = 32
) (
    input logic clk,
    input logic rst_n,

    // DMA command: addresses are in words.
    input logic cmd_start,
    input logic cmd_to_hbm,
    input logic [HBM_ADDR_W-1:0] hbm_base_addr,
    input logic [LOCAL_ADDR_W-1:0] local_base_addr,
    input logic [LEN_W-1:0] word_count,

    output logic busy,
    output logic done,
    output logic error,

    // Local-memory access for initialization/debugging.
    input logic local_wr_en,
    input logic [LOCAL_ADDR_W-1:0] local_wr_addr,
    input logic [DATA_W-1:0] local_wr_data,

    // Matrix-executor write port; used only while DMA is idle.
    input logic exec_wr_en,
    input logic [LOCAL_ADDR_W-1:0] exec_wr_addr,
    input logic [DATA_W-1:0] exec_wr_data,

    input logic [LOCAL_ADDR_W-1:0] local_rd_addr,
    output logic [DATA_W-1:0] local_rd_data
);

    typedef enum logic [2:0] {
        IDLE,
        START_DMA,
        FEED_DMA,
        RECEIVE_DMA,
        WAIT_DMA,
        FINISH
    } state_t;

    state_t state;

    logic [DATA_W-1:0] local_mem [0:LOCAL_DEPTH-1];

    logic dma_start;
    logic dma_busy, dma_done, dma_error;
    logic dma_req, dma_write;
    logic [HBM_ADDR_W-1:0] dma_addr;
    logic [BURST_LEN*DATA_W-1:0] dma_wr_data, dma_rd_data;
    logic dma_ready, hbm_busy, hbm_error;

    logic local_in_valid, local_in_ready;
    logic [DATA_W-1:0] local_in_data;
    logic local_out_valid, local_out_ready;
    logic [DATA_W-1:0] local_out_data;

    logic direction_reg;
    logic [HBM_ADDR_W-1:0] hbm_base_reg;
    logic [LOCAL_ADDR_W-1:0] local_base_reg;
    logic [LEN_W-1:0] count_reg;
    logic [LEN_W-1:0] words_sent;
    logic [LEN_W-1:0] words_received;

    assign busy = (state != IDLE);
    assign dma_start = (state == START_DMA);

    assign local_in_valid =
        (state == FEED_DMA) && (words_sent < count_reg);

    assign local_in_data =
        local_mem[local_base_reg + words_sent];

    assign local_out_ready = (state == RECEIVE_DMA);

    assign local_rd_data =
        (local_rd_addr < LOCAL_DEPTH) ? local_mem[local_rd_addr] : '0;

    // The memory model and DMA are integrated here.
    hbm2_model #(
        .DATA_W(DATA_W),
        .BURST_LEN(BURST_LEN),
        .DEPTH_WORDS(65536),
        .LATENCY_CYCLES(8),
        .ADDR_W(HBM_ADDR_W)
    ) u_hbm (
        .clk(clk),
        .rst_n(rst_n),
        .req(dma_req),
        .write(dma_write),
        .addr(dma_addr),
        .wr_data(dma_wr_data),
        .rd_data(dma_rd_data),
        .busy(hbm_busy),
        .ready(dma_ready),
        .error(hbm_error)
    );

    tpu_dma_engine #(
        .DATA_W(DATA_W),
        .BURST_LEN(BURST_LEN),
        .ADDR_W(HBM_ADDR_W),
        .LEN_W(LEN_W)
    ) u_dma (
        .clk(clk),
        .rst_n(rst_n),
        .start(dma_start),
        .to_hbm(direction_reg),
        .base_addr(hbm_base_reg),
        .word_count(count_reg),
        .busy(dma_busy),
        .done(dma_done),
        .error(dma_error),
        .hbm_req(dma_req),
        .hbm_write(dma_write),
        .hbm_addr(dma_addr),
        .hbm_wr_data(dma_wr_data),
        .hbm_rd_data(dma_rd_data),
        .hbm_ready(dma_ready),
        .hbm_error(hbm_error),
        .local_in_valid(local_in_valid),
        .local_in_data(local_in_data),
        .local_in_ready(local_in_ready),
        .local_out_valid(local_out_valid),
        .local_out_data(local_out_data),
        .local_out_ready(local_out_ready)
    );

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            state          <= IDLE;
            direction_reg  <= 1'b0;
            hbm_base_reg   <= '0;
            local_base_reg <= '0;
            count_reg      <= '0;
            words_sent     <= '0;
            words_received <= '0;
            done           <= 1'b0;
            error          <= 1'b0;
        end else begin
            done <= 1'b0;

            // Permit software/testbench preload only while idle.
            // DMA receive writes have priority during a transfer.
            if (local_out_valid && local_out_ready) begin
                if ((local_base_reg + words_received) < LOCAL_DEPTH)
                    local_mem[local_base_reg + words_received]
                        <= local_out_data;
                else
                    error <= 1'b1;

                words_received <= words_received + 1'b1;
            end else if (exec_wr_en && state == IDLE &&
                         exec_wr_addr < LOCAL_DEPTH) begin
                local_mem[exec_wr_addr] <= exec_wr_data;
            end else if (local_wr_en && state == IDLE &&
                         local_wr_addr < LOCAL_DEPTH) begin
                local_mem[local_wr_addr] <= local_wr_data;
            end

            case (state)
                IDLE: begin
                    error <= 1'b0;

                    if (cmd_start) begin
                        if (word_count == 0 ||
                            (word_count % BURST_LEN) != 0 ||
                            (local_base_addr + word_count) > LOCAL_DEPTH ||
                            (hbm_base_addr + word_count) > 65536) begin
                            error <= 1'b1;
                            done <= 1'b1;
                        end else begin
                            direction_reg  <= cmd_to_hbm;
                            hbm_base_reg   <= hbm_base_addr;
                            local_base_reg <= local_base_addr;
                            count_reg      <= word_count;
                            words_sent     <= '0;
                            words_received <= '0;
                            state          <= START_DMA;
                        end
                    end
                end

                START_DMA: begin
                    if (direction_reg)
                        state <= FEED_DMA;
                    else
                        state <= RECEIVE_DMA;
                end

                FEED_DMA: begin
                    if (local_in_valid && local_in_ready) begin
                        words_sent <= words_sent + 1'b1;

                        if (words_sent + 1 >= count_reg)
                            state <= WAIT_DMA;
                    end
                end

                RECEIVE_DMA: begin
                    // DMA completion is a one-cycle pulse. Handle it here
                    // rather than passing it to WAIT_DMA, which could miss it.
                    if (dma_error) begin
                        error <= 1'b1;
                        done  <= 1'b1;
                        state <= IDLE;
                    end else if (dma_done) begin
                        done  <= 1'b1;
                        state <= IDLE;
                    end
                end

                WAIT_DMA: begin
                    if (dma_error) begin
                        error <= 1'b1;
                        done <= 1'b1;
                        state <= IDLE;
                    end else if (dma_done) begin
                        done <= 1'b1;
                        state <= IDLE;
                    end
                end

                default: state <= IDLE;
            endcase
        end
    end

endmodule
