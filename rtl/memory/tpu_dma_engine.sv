`timescale 1ns/1ps

module tpu_dma_engine #(
    parameter int DATA_W    = 32,
    parameter int BURST_LEN = 4,
    parameter int ADDR_W    = 16,
    parameter int LEN_W     = 32,
    parameter int BEAT_W    = (BURST_LEN <= 1) ? 1 : $clog2(BURST_LEN)
) (
    input  logic clk,
    input  logic rst_n,

    // Command interface
    input  logic start,
    input  logic to_hbm,  // 1: local stream -> HBM; 0: HBM -> local stream
    input  logic [ADDR_W-1:0] base_addr,
    input  logic [LEN_W-1:0] word_count,

    output logic busy,
    output logic done,
    output logic error,

    // HBM model request/response interface
    output logic hbm_req,
    output logic hbm_write,
    output logic [ADDR_W-1:0] hbm_addr,
    output logic [BURST_LEN*DATA_W-1:0] hbm_wr_data,
    input  logic [BURST_LEN*DATA_W-1:0] hbm_rd_data,
    input  logic hbm_ready,
    input  logic hbm_error,

    // Local input stream: used for writes to HBM
    input  logic local_in_valid,
    input  logic [DATA_W-1:0] local_in_data,
    output logic local_in_ready,

    // Local output stream: used for reads from HBM
    output logic local_out_valid,
    output logic [DATA_W-1:0] local_out_data,
    input  logic local_out_ready
);

    typedef enum logic [2:0] {
        IDLE,
        COLLECT,
        ISSUE,
        WAIT_RESP,
        DRAIN
    } state_t;

    state_t state;

    logic [BURST_LEN*DATA_W-1:0] burst_buffer;
    logic [ADDR_W-1:0] base_addr_reg;
    logic [LEN_W-1:0] word_count_reg;
    logic [LEN_W-1:0] words_done;
    logic [BEAT_W-1:0] beat_index;
    logic to_hbm_reg;

    assign busy = (state != IDLE);

    assign hbm_req = (state == ISSUE);
    assign hbm_write = to_hbm_reg;
    assign hbm_addr = base_addr_reg + words_done;
    assign hbm_wr_data = burst_buffer;

    assign local_in_ready = (state == COLLECT);
    assign local_out_valid = (state == DRAIN);
    assign local_out_data =
        burst_buffer[beat_index*DATA_W +: DATA_W];

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            state          <= IDLE;
            base_addr_reg  <= '0;
            word_count_reg <= '0;
            words_done     <= '0;
            beat_index     <= '0;
            to_hbm_reg     <= 1'b0;
            burst_buffer   <= '0;
            done            <= 1'b0;
            error           <= 1'b0;
        end else begin
            done <= 1'b0;

            case (state)
                IDLE: begin
                    if (start) begin
                        error <= 1'b0;

                        if (word_count == 0 ||
                            (word_count % BURST_LEN) != 0) begin
                            error <= 1'b1;
                        end else begin
                            base_addr_reg  <= base_addr;
                            word_count_reg <= word_count;
                            words_done     <= '0;
                            beat_index     <= '0;
                            to_hbm_reg     <= to_hbm;

                            if (to_hbm)
                                state <= COLLECT;
                            else
                                state <= ISSUE;
                        end
                    end
                end

                // Pack one burst from the local input stream.
                COLLECT: begin
                    if (local_in_valid && local_in_ready) begin
                        burst_buffer[beat_index*DATA_W +: DATA_W]
                            <= local_in_data;

                        if (beat_index == BURST_LEN-1) begin
                            beat_index <= '0;
                            state <= ISSUE;
                        end else begin
                            beat_index <= beat_index + 1'b1;
                        end
                    end
                end

                // The request is asserted for this state for one cycle.
                ISSUE: begin
                    state <= WAIT_RESP;
                end

                WAIT_RESP: begin
                    if (hbm_ready) begin
                        if (hbm_error) begin
                            error <= 1'b1;
                            state <= IDLE;
                        end else if (to_hbm_reg) begin
                            if (words_done + BURST_LEN >= word_count_reg) begin
                                done <= 1'b1;
                                state <= IDLE;
                            end else begin
                                words_done <= words_done + BURST_LEN;
                                beat_index <= '0;
                                state <= COLLECT;
                            end
                        end else begin
                            burst_buffer <= hbm_rd_data;
                            beat_index <= '0;
                            state <= DRAIN;
                        end
                    end
                end

                // Drain a read burst to the local output stream.
                DRAIN: begin
                    if (local_out_valid && local_out_ready) begin
                        if (beat_index == BURST_LEN-1) begin
                            beat_index <= '0;

                            if (words_done + BURST_LEN >= word_count_reg) begin
                                done <= 1'b1;
                                state <= IDLE;
                            end else begin
                                words_done <= words_done + BURST_LEN;
                                state <= ISSUE;
                            end
                        end else begin
                            beat_index <= beat_index + 1'b1;
                        end
                    end
                end

                default: state <= IDLE;
            endcase
        end
    end

endmodule
