`timescale 1ns/1ps

module tpu_hbm_matrix_accelerator #(
    parameter int N = 16,
    parameter int MAX_DIM = 64,
    parameter int DATA_W = 8,
    parameter int ACC_W = 32,
    parameter int HBM_ADDR_W = 16,
    parameter int BURST_LEN = 4,
    parameter int LOCAL_DEPTH = 4 * MAX_DIM * MAX_DIM,
    parameter int LOCAL_ADDR_W =
        (LOCAL_DEPTH <= 1) ? 1 : $clog2(LOCAL_DEPTH),
    parameter int DIM_W = $clog2(MAX_DIM + 1),
    parameter int LEN_W = 32,
    parameter int REGION_WORDS = MAX_DIM * MAX_DIM
) (
    input logic clk,
    input logic rst_n,

    // Matrix job: A, B and C are stored in HBM.
    input logic matrix_start,
    input logic [DIM_W-1:0] M,
    input logic [DIM_W-1:0] K,
    input logic [DIM_W-1:0] P,
    input logic [HBM_ADDR_W-1:0] a_hbm_base,
    input logic [HBM_ADDR_W-1:0] b_hbm_base,
    input logic [HBM_ADDR_W-1:0] c_hbm_base,

    output logic matrix_busy,
    output logic matrix_done,
    output logic matrix_error,

    // Manual DMA interface, usable when no matrix job is running.
    input logic dma_cmd_start,
    input logic dma_cmd_to_hbm,
    input logic [HBM_ADDR_W-1:0] dma_hbm_base,
    input logic [LOCAL_ADDR_W-1:0] dma_local_base,
    input logic [LEN_W-1:0] dma_word_count,
    output logic dma_busy,
    output logic dma_done,
    output logic dma_error,

    // Local-memory debug/preload interface.
    input logic local_wr_en,
    input logic [LOCAL_ADDR_W-1:0] local_wr_addr,
    input logic [31:0] local_wr_data,
    input logic [LOCAL_ADDR_W-1:0] local_rd_addr,
    output logic [31:0] local_rd_data
);

    localparam int A_LOCAL = 0;
    localparam int B_LOCAL = REGION_WORDS;
    localparam int C_LOCAL = 2 * REGION_WORDS;

    typedef enum logic [3:0] {
        IDLE,
        LOAD_A_START, LOAD_A_WAIT,
        LOAD_B_START, LOAD_B_WAIT,
        EXEC_START, EXEC_WAIT,
        STORE_C_START, STORE_C_WAIT,
        COMPLETE, FAILED
    } state_t;

    state_t state;

    logic mem_cmd_start, mem_cmd_to_hbm;
    logic [HBM_ADDR_W-1:0] mem_hbm_base;
    logic [LOCAL_ADDR_W-1:0] mem_local_base;
    logic [LEN_W-1:0] mem_word_count;

    logic mem_busy, mem_done, mem_error;
    logic [LOCAL_ADDR_W-1:0] exec_rd_addr;
    logic [31:0] exec_rd_data;
    logic exec_wr_en;
    logic [LOCAL_ADDR_W-1:0] exec_wr_addr;
    logic [31:0] exec_wr_data;

    logic exec_start, exec_busy, exec_done, exec_error;
    logic [LOCAL_ADDR_W-1:0] selected_rd_addr;
    logic exec_active;

    logic [LEN_W-1:0] a_transfer_words;
    logic [LEN_W-1:0] b_transfer_words;
    logic [LEN_W-1:0] c_transfer_words;

    assign a_transfer_words = LEN_W'(M) * LEN_W'(MAX_DIM);
    assign b_transfer_words = LEN_W'(K) * LEN_W'(MAX_DIM);
    assign c_transfer_words = LEN_W'(M) * LEN_W'(MAX_DIM);

    assign matrix_busy = (state != IDLE) &&
                         (state != COMPLETE) &&
                         (state != FAILED);

    assign exec_active = (state == EXEC_START) ||
                         (state == EXEC_WAIT);

    assign exec_start = (state == EXEC_START);

    // Matrix execution owns the local read port while active.
    assign selected_rd_addr = exec_active ?
                              exec_rd_addr : local_rd_addr;
    assign local_rd_data = (state == IDLE) ?
                           mem_local_rd_data : mem_local_rd_data;

    logic [31:0] mem_local_rd_data;

    // Matrix jobs and manual DMA commands share one DMA/local-memory unit.
    always_comb begin
        mem_cmd_start    = 1'b0;
        mem_cmd_to_hbm   = dma_cmd_to_hbm;
        mem_hbm_base     = dma_hbm_base;
        mem_local_base   = dma_local_base;
        mem_word_count   = dma_word_count;

        if (state == IDLE) begin
            mem_cmd_start = dma_cmd_start;
        end else begin
            mem_cmd_to_hbm = 1'b0;

            case (state)
                LOAD_A_START: begin
                    mem_cmd_start  = 1'b1;
                    mem_hbm_base   = a_hbm_base;
                    mem_local_base = LOCAL_ADDR_W'(A_LOCAL);
                    mem_word_count = a_transfer_words;
                end

                LOAD_B_START: begin
                    mem_cmd_start  = 1'b1;
                    mem_hbm_base   = b_hbm_base;
                    mem_local_base = LOCAL_ADDR_W'(B_LOCAL);
                    mem_word_count = b_transfer_words;
                end

                STORE_C_START: begin
                    mem_cmd_start  = 1'b1;
                    mem_cmd_to_hbm = 1'b1;
                    mem_hbm_base   = c_hbm_base;
                    mem_local_base = LOCAL_ADDR_W'(C_LOCAL);
                    mem_word_count = c_transfer_words;
                end

                default: ;
            endcase
        end
    end

    tpu_dma_local_memory #(
        .DATA_W(32),
        .BURST_LEN(BURST_LEN),
        .HBM_ADDR_W(HBM_ADDR_W),
        .LOCAL_DEPTH(LOCAL_DEPTH),
        .LOCAL_ADDR_W(LOCAL_ADDR_W),
        .LEN_W(LEN_W)
    ) u_memory (
        .clk(clk),
        .rst_n(rst_n),

        .cmd_start(mem_cmd_start),
        .cmd_to_hbm(mem_cmd_to_hbm),
        .hbm_base_addr(mem_hbm_base),
        .local_base_addr(mem_local_base),
        .word_count(mem_word_count),

        .busy(mem_busy),
        .done(mem_done),
        .error(mem_error),

        .local_wr_en((state == IDLE) && local_wr_en),
        .local_wr_addr(local_wr_addr),
        .local_wr_data(local_wr_data),

        .exec_wr_en(exec_wr_en && exec_active),
        .exec_wr_addr(exec_wr_addr),
        .exec_wr_data(exec_wr_data),

        .local_rd_addr(selected_rd_addr),
        .local_rd_data(mem_local_rd_data)
    );

    tpu_memory_matrix_executor #(
        .N(N),
        .DATA_W(DATA_W),
        .ACC_W(ACC_W),
        .MAX_DIM(MAX_DIM),
        .LOCAL_DEPTH(LOCAL_DEPTH),
        .LOCAL_ADDR_W(LOCAL_ADDR_W),
        .DIM_W(DIM_W)
    ) u_executor (
        .clk(clk),
        .rst_n(rst_n),

        .start(exec_start),
        .M(M),
        .K(K),
        .P(P),

        .a_base(LOCAL_ADDR_W'(A_LOCAL)),
        .b_base(LOCAL_ADDR_W'(B_LOCAL)),
        .c_base(LOCAL_ADDR_W'(C_LOCAL)),

        .busy(exec_busy),
        .done(exec_done),
        .error(exec_error),

        .mem_rd_addr(exec_rd_addr),
        .mem_rd_data(mem_local_rd_data),

        .mem_wr_en(exec_wr_en),
        .mem_wr_addr(exec_wr_addr),
        .mem_wr_data(exec_wr_data)
    );

    // The executor writes only during its active phase.
    // The local-memory wrapper accepts external writes only when idle.
    // Executor writes are routed through the same synchronous local memory.
    // This requires the local memory's write path to be shared; see note below.

    assign dma_busy = mem_busy;
    assign dma_done = mem_done;
    assign dma_error = mem_error;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            state        <= IDLE;
            matrix_done  <= 1'b0;
            matrix_error <= 1'b0;
        end else begin
            matrix_done <= 1'b0;

            case (state)
                IDLE: begin
                    matrix_error <= 1'b0;

                    if (matrix_start) begin
                        if (M == 0 || K == 0 || P == 0 ||
                            M > MAX_DIM || K > MAX_DIM ||
                            P > MAX_DIM ||
                            (MAX_DIM % BURST_LEN) != 0) begin
                            matrix_error <= 1'b1;
                            state <= FAILED;
                        end else begin
                            state <= LOAD_A_START;
                        end
                    end
                end

                LOAD_A_START: state <= LOAD_A_WAIT;

                LOAD_A_WAIT: begin
                    if (mem_error) begin
                        matrix_error <= 1'b1;
                        state <= FAILED;
                    end else if (mem_done) begin
                        state <= LOAD_B_START;
                    end
                end

                LOAD_B_START: state <= LOAD_B_WAIT;

                LOAD_B_WAIT: begin
                    if (mem_error) begin
                        matrix_error <= 1'b1;
                        state <= FAILED;
                    end else if (mem_done) begin
                        state <= EXEC_START;
                    end
                end

                EXEC_START: state <= EXEC_WAIT;

                EXEC_WAIT: begin
                    if (exec_error) begin
                        matrix_error <= 1'b1;
                        state <= FAILED;
                    end else if (exec_done) begin
                        state <= STORE_C_START;
                    end
                end

                STORE_C_START: state <= STORE_C_WAIT;

                STORE_C_WAIT: begin
                    if (mem_error) begin
                        matrix_error <= 1'b1;
                        state <= FAILED;
                    end else if (mem_done) begin
                        state <= COMPLETE;
                    end
                end

                COMPLETE: begin
                    matrix_done <= 1'b1;
                    state <= IDLE;
                end

                FAILED: begin
                    matrix_done <= 1'b1;
                    state <= IDLE;
                end

                default: state <= IDLE;
            endcase
        end
    end

endmodule
