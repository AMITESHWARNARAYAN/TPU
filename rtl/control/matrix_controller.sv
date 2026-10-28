`timescale 1ns/1ps

module matrix_controller #(
    parameter int N       = 16,
    parameter int MAX_DIM = 64,
    parameter int DATA_W  = 8,
    parameter int ACC_W   = 32,
    parameter int DIM_W   = $clog2(MAX_DIM+1),
    parameter int IDX_W   = (N <= 2) ? 1 : $clog2(N),
    parameter int K_W     = $clog2(N+1),
    parameter int COUNT_W = $clog2(N+1)
) (
    input logic clk,
    input logic rst_n,

    // Host writes A or B before starting a multiplication.
    input logic                 host_wr_en,
    input logic                 host_wr_operand, // 0 = A, 1 = B
    input logic [DIM_W-1:0]     host_wr_row,
    input logic [DIM_W-1:0]     host_wr_col,
    input logic signed [DATA_W-1:0] host_wr_data,

    // Matrix dimensions: A[M x K] * B[K x P] = C[M x P].
    input logic                 start,
    input logic [DIM_W-1:0]     M,
    input logic [DIM_W-1:0]     K,
    input logic [DIM_W-1:0]     P,

    output logic busy,
    output logic done,
    output logic error,

    // Host result read port.
    input logic                 host_rd_en,
    input logic [DIM_W-1:0]     host_rd_row,
    input logic [DIM_W-1:0]     host_rd_col,
    output logic signed [ACC_W-1:0] host_rd_data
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

    logic signed [DATA_W-1:0] a_mem [0:MAX_DIM-1][0:MAX_DIM-1];
    logic signed [DATA_W-1:0] b_mem [0:MAX_DIM-1][0:MAX_DIM-1];
    logic signed [ACC_W-1:0]  c_mem [0:MAX_DIM-1][0:MAX_DIM-1];

    logic [DIM_W-1:0] m_reg, k_reg, p_reg;
    logic [DIM_W-1:0] row_base, col_base, k_base;

    logic [IDX_W-1:0] local_r, local_c;
    logic [COUNT_W-1:0] k_len;

    logic mxu_wr_en, mxu_wr_operand;
    logic [IDX_W-1:0] mxu_wr_row, mxu_wr_col;
    logic signed [DATA_W-1:0] mxu_wr_data;

    logic mxu_start, mxu_first_k;
    logic mxu_busy, mxu_done, mxu_error;

    logic [N*N*ACC_W-1:0] mxu_c_out;

    logic [DIM_W-1:0] global_row, global_col;

    assign busy = (state != IDLE) &&
                  (state != FINISH) &&
                  (state != ERROR_STATE);

    // Derive the active reduction length for the current K tile.
    always_comb begin
        if ((k_reg - k_base) >= N)
            k_len = N;
        else
            k_len = k_reg - k_base;
    end

    // Connect the tile engine's write and start interfaces.
    always_comb begin
        mxu_wr_en     = 1'b0;
        mxu_wr_operand = 1'b0;
        mxu_wr_row    = local_r;
        mxu_wr_col    = local_c;
        mxu_wr_data   = '0;
        mxu_start     = 1'b0;
        mxu_first_k   = (k_base == 0);

        case (state)
            LOAD_A: begin
                mxu_wr_en      = 1'b1;
                mxu_wr_operand = 1'b0;
                if ((row_base + local_r) < m_reg &&
                    (k_base + local_c) < k_reg)
                    mxu_wr_data = a_mem[row_base + local_r]
                                       [k_base + local_c];
            end

            LOAD_B: begin
                mxu_wr_en      = 1'b1;
                mxu_wr_operand = 1'b1;
                if ((k_base + local_r) < k_reg &&
                    (col_base + local_c) < p_reg)
                    mxu_wr_data = b_mem[k_base + local_r]
                                       [col_base + local_c];
            end

            START_MXU: mxu_start = 1'b1;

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
        .k_len(k_len),
        .first_k(mxu_first_k),

        .busy(mxu_busy),
        .done(mxu_done),
        .error(mxu_error),

        .c_out(mxu_c_out)
    );

    // Host writes matrices and reads results.
    // The controller owns writes to C during STORE_C.
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            host_rd_data <= '0;
        end else begin
            if (host_rd_en &&
                host_rd_row < MAX_DIM &&
                host_rd_col < MAX_DIM)
                host_rd_data <= c_mem[host_rd_row][host_rd_col];

            if (state == IDLE && host_wr_en &&
                host_wr_row < MAX_DIM &&
                host_wr_col < MAX_DIM) begin
                if (host_wr_operand == 1'b0)
                    a_mem[host_wr_row][host_wr_col] <= host_wr_data;
                else
                    b_mem[host_wr_row][host_wr_col] <= host_wr_data;
            end

            if (state == STORE_C &&
                (row_base + local_r) < m_reg &&
                (col_base + local_c) < p_reg)
                c_mem[row_base + local_r]
                     [col_base + local_c] <=
                    $signed(mxu_c_out[
                        ((local_r*N)+local_c)*ACC_W +: ACC_W
                    ]);
        end
    end

    // Tile traversal FSM.
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            state    <= IDLE;
            m_reg    <= '0;
            k_reg    <= '0;
            p_reg    <= '0;
            row_base <= '0;
            col_base <= '0;
            k_base   <= '0;
            local_r  <= '0;
            local_c  <= '0;
            done     <= 1'b0;
            error    <= 1'b0;
        end else begin
            done <= 1'b0;

            case (state)
                IDLE: begin
                    error <= 1'b0;

                    if (start) begin
                        if (M == 0 || K == 0 || P == 0 ||
                            M > MAX_DIM || K > MAX_DIM ||
                            P > MAX_DIM) begin
                            error <= 1'b1;
                            state <= ERROR_STATE;
                        end else begin
                            m_reg    <= M;
                            k_reg    <= K;
                            p_reg    <= P;
                            row_base <= '0;
                            col_base <= '0;
                            k_base   <= '0;
                            local_r  <= '0;
                            local_c  <= '0;
                            state    <= LOAD_A;
                        end
                    end
                end

                LOAD_A: begin
                    if (local_c == N-1) begin
                        local_c <= '0;
                        if (local_r == N-1) begin
                            local_r <= '0;
                            state   <= LOAD_B;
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
                            state   <= START_MXU;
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
                            k_base  <= k_base + N;
                            local_r <= '0;
                            local_c <= '0;
                            state   <= LOAD_A;
                        end else begin
                            local_r <= '0;
                            local_c <= '0;
                            state   <= STORE_C;
                        end
                    end
                end

                STORE_C: begin
                    if (local_c == N-1) begin
                        local_c <= '0;
                        if (local_r == N-1) begin
                            local_r <= '0;
                            k_base  <= '0;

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
                    done  <= 1'b1;
                    state <= IDLE;
                end

                ERROR_STATE: begin
                    done  <= 1'b1;
                    state <= IDLE;
                end

                default: state <= IDLE;
            endcase
        end
    end

endmodule
