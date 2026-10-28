`timescale 1ns/1ps

module tpu_memory_matrix_executor #(
    parameter int N = 16,
    parameter int DATA_W = 8,
    parameter int ACC_W = 32,
    parameter int MAX_DIM = 64,
    parameter int LOCAL_DEPTH = 4096,
    parameter int LOCAL_ADDR_W =
        (LOCAL_DEPTH <= 1) ? 1 : $clog2(LOCAL_DEPTH),
    parameter int DIM_W = $clog2(MAX_DIM + 1),
    parameter int IDX_W = (N <= 2) ? 1 : $clog2(N),
    parameter int K_W = $clog2(N + 1),
    parameter int TILE_COUNT_W = $clog2(MAX_DIM + N + 1)
) (
    input logic clk,
    input logic rst_n,

    input logic start,
    input logic [DIM_W-1:0] M,
    input logic [DIM_W-1:0] K,
    input logic [DIM_W-1:0] P,

    input logic [LOCAL_ADDR_W-1:0] a_base,
    input logic [LOCAL_ADDR_W-1:0] b_base,
    input logic [LOCAL_ADDR_W-1:0] c_base,

    output logic busy,
    output logic done,
    output logic error,

    // Shared local-memory read port.
    output logic [LOCAL_ADDR_W-1:0] mem_rd_addr,
    input logic [31:0] mem_rd_data,

    // Shared local-memory write port.
    output logic mem_wr_en,
    output logic [LOCAL_ADDR_W-1:0] mem_wr_addr,
    output logic [31:0] mem_wr_data
);

    typedef enum logic [3:0] {
        IDLE,
        LOAD_A,
        LOAD_B,
        START_MXU,
        WAIT_MXU,
        STORE_C,
        FINISH,
        ERROR_STATE
    } state_t;

    state_t state;

    logic [DIM_W-1:0] m_reg, k_reg, p_reg;
    logic [LOCAL_ADDR_W-1:0] a_base_reg, b_base_reg, c_base_reg;

    logic [TILE_COUNT_W-1:0] row_base, col_base, k_base;
    logic [IDX_W-1:0] local_r, local_c;
    logic [K_W-1:0] active_k_len;

    logic mxu_wr_en, mxu_wr_operand;
    logic [IDX_W-1:0] mxu_wr_row, mxu_wr_col;
    logic signed [DATA_W-1:0] mxu_wr_data;

    logic mxu_start, mxu_first_k;
    logic mxu_busy, mxu_done, mxu_error;
    logic [N*N*ACC_W-1:0] mxu_c_out;

    integer global_row;
    integer global_col;
    integer global_k;
    integer memory_address;
    integer tile_index;

    // Use widened arithmetic so base + rows*MAX_DIM cannot wrap
    // at the local-memory address width before range validation.
    function automatic logic matrix_region_fits(
        input logic [LOCAL_ADDR_W-1:0] base,
        input logic [DIM_W-1:0] rows
    );
        logic [63:0] base_wide;
        logic [63:0] rows_wide;
        logic [63:0] end_addr;
        begin
            base_wide = base;
            rows_wide = rows;
            end_addr = base_wide + rows_wide * MAX_DIM;
            matrix_region_fits = (end_addr <= LOCAL_DEPTH);
        end
    endfunction

    assign busy = (state != IDLE) &&
                  (state != FINISH) &&
                  (state != ERROR_STATE);

    always_comb begin
        if ((k_reg - k_base) >= N)
            active_k_len = K_W'(N);
        else
            active_k_len = K_W'(k_reg - k_base);
    end

    always_comb begin
        global_row = 0;
        global_col = 0;
        global_k = 0;
        memory_address = 0;
        tile_index = local_r * N + local_c;

        mem_rd_addr = '0;
        mem_wr_en = 1'b0;
        mem_wr_addr = '0;
        mem_wr_data = '0;

        mxu_wr_en = 1'b0;
        mxu_wr_operand = 1'b0;
        mxu_wr_row = local_r;
        mxu_wr_col = local_c;
        mxu_wr_data = '0;
        mxu_start = 1'b0;
        mxu_first_k = (k_base == 0);

        case (state)
            LOAD_A: begin
                mxu_wr_en = 1'b1;
                mxu_wr_operand = 1'b0;

                global_row = row_base + local_r;
                global_k = k_base + local_c;

                if (global_row < m_reg && global_k < k_reg) begin
                    memory_address = a_base_reg +
                                     global_row * MAX_DIM + global_k;
                    mem_rd_addr = LOCAL_ADDR_W'(memory_address);
                    mxu_wr_data = DATA_W'(mem_rd_data);
                end
            end

            LOAD_B: begin
                mxu_wr_en = 1'b1;
                mxu_wr_operand = 1'b1;

                global_k = k_base + local_r;
                global_col = col_base + local_c;

                if (global_k < k_reg && global_col < p_reg) begin
                    memory_address = b_base_reg +
                                     global_k * MAX_DIM + global_col;
                    mem_rd_addr = LOCAL_ADDR_W'(memory_address);
                    mxu_wr_data = DATA_W'(mem_rd_data);
                end
            end

            START_MXU: mxu_start = 1'b1;

            STORE_C: begin
                global_row = row_base + local_r;
                global_col = col_base + local_c;

                if (global_row < m_reg && global_col < p_reg) begin
                    memory_address = c_base_reg +
                                     global_row * MAX_DIM + global_col;
                    mem_wr_en = 1'b1;
                    mem_wr_addr = LOCAL_ADDR_W'(memory_address);
                    mem_wr_data = mxu_c_out[
                        ((local_r * N + local_c) * ACC_W) +: ACC_W
                    ];
                end
            end

            default: ;
        endcase
    end

    mxu_tile_engine #(
        .N(N),
        .DATA_W(DATA_W),
        .ACC_W(ACC_W)
    ) u_mxu (
        .clk(clk),
        .rst_n(rst_n),

        .wr_en(mxu_wr_en),
        .wr_operand(mxu_wr_operand),
        .wr_row(mxu_wr_row),
        .wr_col(mxu_wr_col),
        .wr_data(mxu_wr_data),

        .start(mxu_start),
        .k_len(active_k_len),
        .first_k(mxu_first_k),

        .busy(mxu_busy),
        .done(mxu_done),
        .error(mxu_error),
        .c_out(mxu_c_out)
    );

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            state <= IDLE;
            m_reg <= '0;
            k_reg <= '0;
            p_reg <= '0;
            a_base_reg <= '0;
            b_base_reg <= '0;
            c_base_reg <= '0;
            row_base <= '0;
            col_base <= '0;
            k_base <= '0;
            local_r <= '0;
            local_c <= '0;
            done <= 1'b0;
            error <= 1'b0;
        end else begin
            done <= 1'b0;

            case (state)
                IDLE: begin
                    error <= 1'b0;

                    if (start) begin
                        // Conservative validation: all three maximum-sized
                        // row-strided matrix regions must fit in local memory.
                        if (N < 1 || MAX_DIM < 1 || LOCAL_DEPTH < 1 ||
                            M == 0 || K == 0 || P == 0 ||
                            M > MAX_DIM || K > MAX_DIM || P > MAX_DIM ||
                            !matrix_region_fits(a_base, M) ||
                            !matrix_region_fits(b_base, K) ||
                            !matrix_region_fits(c_base, M)) begin
                            error <= 1'b1;
                            state <= ERROR_STATE;
                        end else begin
                            m_reg <= M;
                            k_reg <= K;
                            p_reg <= P;
                            a_base_reg <= a_base;
                            b_base_reg <= b_base;
                            c_base_reg <= c_base;
                            row_base <= '0;
                            col_base <= '0;
                            k_base <= '0;
                            local_r <= '0;
                            local_c <= '0;
                            state <= LOAD_A;
                        end
                    end
                end

                LOAD_A: begin
                    if (local_c == N-1) begin
                        local_c <= '0;
                        if (local_r == N-1) begin
                            local_r <= '0;
                            state <= LOAD_B;
                        end else
                            local_r <= local_r + 1'b1;
                    end else
                        local_c <= local_c + 1'b1;
                end

                LOAD_B: begin
                    if (local_c == N-1) begin
                        local_c <= '0;
                        if (local_r == N-1) begin
                            local_r <= '0;
                            state <= START_MXU;
                        end else
                            local_r <= local_r + 1'b1;
                    end else
                        local_c <= local_c + 1'b1;
                end

                START_MXU: state <= WAIT_MXU;

                WAIT_MXU: begin
                    if (mxu_error) begin
                        error <= 1'b1;
                        state <= ERROR_STATE;
                    end else if (mxu_done) begin
                        if ((k_base + N) < k_reg) begin
                            k_base <= k_base + N;
                            local_r <= '0;
                            local_c <= '0;
                            state <= LOAD_A;
                        end else begin
                            local_r <= '0;
                            local_c <= '0;
                            state <= STORE_C;
                        end
                    end
                end

                STORE_C: begin
                    if (local_c == N-1) begin
                        local_c <= '0;

                        if (local_r == N-1) begin
                            local_r <= '0;
                            k_base <= '0;

                            if ((col_base + N) < p_reg) begin
                                col_base <= col_base + N;
                                state <= LOAD_A;
                            end else if ((row_base + N) < m_reg) begin
                                col_base <= '0;
                                row_base <= row_base + N;
                                state <= LOAD_A;
                            end else begin
                                state <= FINISH;
                            end
                        end else
                            local_r <= local_r + 1'b1;
                    end else
                        local_c <= local_c + 1'b1;
                end

                FINISH: begin
                    done <= 1'b1;
                    state <= IDLE;
                end

                ERROR_STATE: begin
                    done <= 1'b1;
                    state <= IDLE;
                end

                default: state <= IDLE;
            endcase
        end
    end

endmodule
