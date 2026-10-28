`timescale 1ns/1ps

module mxu_tile_engine #(
    parameter int N      = 16,
    parameter int DATA_W = 8,
    parameter int ACC_W  = 32,
    parameter int IDX_W  = (N <= 2) ? 1 : $clog2(N),
    parameter int K_W    = $clog2(N+1),
    parameter int CNT_W  = $clog2(3*N+1)
) (
    input  logic clk,
    input  logic rst_n,

    // Tile loading interface
    input  logic                 wr_en,
    input  logic                 wr_operand, // 0 = A, 1 = B
    input  logic [IDX_W-1:0]     wr_row,
    input  logic [IDX_W-1:0]     wr_col,
    input  logic signed [DATA_W-1:0] wr_data,

    // Start one tile operation
    input  logic                 start,
    input  logic [K_W-1:0]       k_len,
    input  logic                 first_k,

    output logic                 busy,
    output logic                 done,
    output logic                 error,

    // Packed N x N output tile
    output logic [N*N*ACC_W-1:0] c_out
);

    typedef enum logic [1:0] {
        IDLE,
        CLEAR_ACC,
        STREAM,
        DONE
    } state_t;

    state_t state;

    logic signed [DATA_W-1:0] a_mem [0:N-1][0:N-1];
    logic signed [DATA_W-1:0] b_mem [0:N-1][0:N-1];

    logic signed [DATA_W-1:0] a_bus [0:N-1];
    logic signed [DATA_W-1:0] b_bus [0:N-1];

    logic [K_W-1:0] k_len_reg;
    logic [CNT_W-1:0] stream_count;
    logic first_k_reg;

    logic array_enable;
    logic array_clear;

    logic [N*DATA_W-1:0] a_packed;
    logic [N*DATA_W-1:0] b_packed;

    assign array_enable = (state == STREAM);
    assign array_clear  = (state == CLEAR_ACC);

    assign busy = (state == CLEAR_ACC) || (state == STREAM);
    assign done = (state == DONE);

    // Load matrix tiles while idle.
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            state        <= IDLE;
            stream_count <= '0;
            k_len_reg    <= '0;
            first_k_reg  <= 1'b0;
            error        <= 1'b0;
        end else begin
            case (state)
                IDLE: begin
                    error <= 1'b0;

                    if (wr_en) begin
                        if (wr_row < N && wr_col < N) begin
                            if (wr_operand == 1'b0)
                                a_mem[wr_row][wr_col] <= wr_data;
                            else
                                b_mem[wr_row][wr_col] <= wr_data;
                        end
                    end

                    if (start) begin
                        if (k_len == 0 || k_len > N) begin
                            error <= 1'b1;
                            state <= DONE;
                        end else begin
                            k_len_reg   <= k_len;
                            first_k_reg <= first_k;
                            stream_count <= '0;

                            if (first_k)
                                state <= CLEAR_ACC;
                            else
                                state <= STREAM;
                        end
                    end
                end

                CLEAR_ACC: begin
                    stream_count <= '0;
                    state <= STREAM;
                end

                STREAM: begin
                    if (stream_count == (2*N + k_len_reg - 3)) begin
                        state <= DONE;
                    end else begin
                        stream_count <= stream_count + 1'b1;
                    end
                end

                DONE: begin
                    state <= IDLE;
                end

                default: state <= IDLE;
            endcase
        end
    end

    // Systolic input skew:
    // Row i receives A[i][k] at cycle i+k.
    // Column j receives B[k][j] at cycle j+k.
    always_comb begin
        for (int i = 0; i < N; i++) begin
            a_bus[i] = '0;
            if (state == STREAM &&
                stream_count >= i &&
                (stream_count - i) < k_len_reg) begin
                a_bus[i] = a_mem[i][stream_count - i];
            end
        end

        for (int j = 0; j < N; j++) begin
            b_bus[j] = '0;
            if (state == STREAM &&
                stream_count >= j &&
                (stream_count - j) < k_len_reg) begin
                b_bus[j] = b_mem[stream_count - j][j];
            end
        end
    end

    generate
        for (genvar i = 0; i < N; i++) begin : gen_pack
            assign a_packed[i*DATA_W +: DATA_W] = a_bus[i];
            assign b_packed[i*DATA_W +: DATA_W] = b_bus[i];
        end
    endgenerate

    systolic_array #(
        .N(N),
        .DATA_W(DATA_W),
        .ACC_W(ACC_W)
    ) u_array (
        .clk(clk),
        .rst_n(rst_n),
        .enable(array_enable),
        .clear_acc(array_clear),
        .a_in(a_packed),
        .b_in(b_packed),
        .acc_out(c_out)
    );

endmodule
