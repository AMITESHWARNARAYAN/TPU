`timescale 1ns/1ps

// ============================================================================
// Google TPU v4 Parameterized NxN Systolic Matrix Multiply Unit (MXU)
// ============================================================================
// Features:
// 1. Weight-Stationary NxN array of Processing Elements (PEs)
// 2. Parameterized Hardware Input Skew Buffers (Row i delayed by i cycles)
// 3. Parameterized Hardware Output De-skew Buffers (Col j delayed by N-1-j cycles)
// 4. Vertical weight shifting for double-buffered loading
// ============================================================================

module tpu_v4_systolic_array #(
    parameter int N       = 4,
    parameter int DATA_W  = 8,
    parameter int ACC_W   = 32,
    parameter int VEC_W   = N * DATA_W,
    parameter int ACC_VEC = N * ACC_W
) (
    input  logic                 clk,
    input  logic                 rst_n,
    input  logic                 enable,

    // Weight double-buffering control
    input  logic                 weight_load_en,
    input  logic                 weight_swap,
    input  logic [VEC_W-1:0]     weight_in, // One INT8 per column

    // Unskewed input activation vector (one INT8 per row)
    input  logic [VEC_W-1:0]     act_in,

    // Synchronized deskewed output partial sums (one 32-bit INT32 per col)
    output logic [ACC_VEC-1:0]   acc_out
);

    // Unpack inputs
    wire signed [DATA_W-1:0] a_row_in [0:N-1];
    wire signed [DATA_W-1:0] w_col_in [0:N-1];

    genvar i;
    generate
        for (i = 0; i < N; i++) begin : gen_unpack
            assign a_row_in[i] = act_in[i*DATA_W +: DATA_W];
            assign w_col_in[i] = weight_in[i*DATA_W +: DATA_W];
        end
    endgenerate

    // =========================================================================
    // 1. Parameterized Input Skew Buffers (Row i delayed by i cycles)
    // =========================================================================
    logic signed [DATA_W-1:0] skewed_act [0:N-1];

    genvar r_idx;
    generate
        for (r_idx = 0; r_idx < N; r_idx++) begin : gen_skew_row
            if (r_idx == 0) begin : gen_row0
                assign skewed_act[0] = a_row_in[0];
            end else begin : gen_row_delay
                logic signed [DATA_W-1:0] skew_pipe [0:r_idx-1];
                always_ff @(posedge clk or negedge rst_n) begin
                    if (!rst_n) begin
                        for (int k = 0; k < r_idx; k++) skew_pipe[k] <= '0;
                    end else if (enable) begin
                        skew_pipe[0] <= a_row_in[r_idx];
                        for (int k = 1; k < r_idx; k++) begin
                            skew_pipe[k] <= skew_pipe[k-1];
                        end
                    end
                end
                assign skewed_act[r_idx] = skew_pipe[r_idx-1];
            end
        end
    endgenerate

    // =========================================================================
    // 2. NxN PE Array Grid Interconnections
    // =========================================================================
    logic signed [DATA_W-1:0] act_h   [0:N-1][0:N];   // Horizontal activations
    logic signed [ACC_W-1:0]  sum_v   [0:N][0:N-1];   // Vertical partial sums
    logic signed [DATA_W-1:0] w_chain [0:N][0:N-1];   // Vertical weight shift chain

    genvar r, c;
    generate
        for (r = 0; r < N; r++) begin : gen_in_act
            assign act_h[r][0] = skewed_act[r];
        end
        for (c = 0; c < N; c++) begin : gen_in_col
            assign sum_v[0][c]   = '0; // Top partial sum starts at 0
            assign w_chain[0][c] = w_col_in[c];
        end
    endgenerate

    // Instantiate N x N PEs
    generate
        for (r = 0; r < N; r++) begin : gen_pe_row
            for (c = 0; c < N; c++) begin : gen_pe_col
                tpu_v4_pe #(
                    .DATA_W(DATA_W),
                    .ACC_W(ACC_W)
                ) u_pe (
                    .clk(clk),
                    .rst_n(rst_n),
                    .enable(enable),

                    .weight_load_en(weight_load_en),
                    .weight_swap(weight_swap),
                    .weight_in(w_chain[r][c]),
                    .weight_out(w_chain[r+1][c]),

                    .act_in(act_h[r][c]),
                    .act_out(act_h[r][c+1]),

                    .sum_in(sum_v[r][c]),
                    .sum_out(sum_v[r+1][c])
                );
            end
        end
    endgenerate

    // =========================================================================
    // 3. Parameterized Output De-skew Buffers (Col j delayed by N - 1 - j cycles)
    // =========================================================================
    logic signed [ACC_W-1:0] deskewed_sum [0:N-1];

    genvar c_idx;
    generate
        for (c_idx = 0; c_idx < N; c_idx++) begin : gen_deskew_col
            localparam int DELAY = N - 1 - c_idx;
            if (DELAY == 0) begin : gen_col_nodelay
                assign deskewed_sum[c_idx] = sum_v[N][c_idx];
            end else begin : gen_col_delay
                logic signed [ACC_W-1:0] deskew_pipe [0:DELAY-1];
                always_ff @(posedge clk or negedge rst_n) begin
                    if (!rst_n) begin
                        for (int k = 0; k < DELAY; k++) deskew_pipe[k] <= '0;
                    end else if (enable) begin
                        deskew_pipe[0] <= sum_v[N][c_idx];
                        for (int k = 1; k < DELAY; k++) begin
                            deskew_pipe[k] <= deskew_pipe[k-1];
                        end
                    end
                end
                assign deskewed_sum[c_idx] = deskew_pipe[DELAY-1];
            end
        end
    endgenerate

    // Pack aligned outputs into output bus
    generate
        for (i = 0; i < N; i++) begin : gen_pack_acc
            assign acc_out[i*ACC_W +: ACC_W] = deskewed_sum[i];
        end
    endgenerate

endmodule
