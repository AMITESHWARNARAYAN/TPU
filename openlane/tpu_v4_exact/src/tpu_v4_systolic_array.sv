`timescale 1ns/1ps

// ============================================================================
// Google TPU v4 4x4 Systolic Matrix Multiply Unit (MXU)
// ============================================================================
// Features:
// 1. Weight-Stationary 4x4 array of PEs
// 2. Hardware Input Skew Registers (aligns horizontal wavefront)
// 3. Hardware Output De-skew Registers (aligns vertical result vectors)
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
    input  logic [VEC_W-1:0]     weight_in, // One INT8 per column [31:0]

    // Unskewed input activation vector (one INT8 per row [31:0])
    input  logic [VEC_W-1:0]     act_in,

    // Synchronized deskewed output partial sums (one 32-bit INT32 per col [127:0])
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
    // 1. Input Skew Buffers (Row i delayed by i cycles)
    // =========================================================================
    logic signed [DATA_W-1:0] skewed_act [0:N-1];

    // Row 0: 0 delay
    assign skewed_act[0] = a_row_in[0];

    // Row 1: 1 delay
    logic signed [DATA_W-1:0] skew_r1;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) skew_r1 <= '0;
        else if (enable) skew_r1 <= a_row_in[1];
    end
    assign skewed_act[1] = skew_r1;

    // Row 2: 2 delays
    logic signed [DATA_W-1:0] skew_r2 [0:1];
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            skew_r2[0] <= '0;
            skew_r2[1] <= '0;
        end else if (enable) begin
            skew_r2[0] <= a_row_in[2];
            skew_r2[1] <= skew_r2[0];
        end
    end
    assign skewed_act[2] = skew_r2[1];

    // Row 3: 3 delays
    logic signed [DATA_W-1:0] skew_r3 [0:2];
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            skew_r3[0] <= '0;
            skew_r3[1] <= '0;
            skew_r3[2] <= '0;
        end else if (enable) begin
            skew_r3[0] <= a_row_in[3];
            skew_r3[1] <= skew_r3[0];
            skew_r3[2] <= skew_r3[1];
        end
    end
    assign skewed_act[3] = skew_r3[2];

    // =========================================================================
    // 2. 4x4 PE Array Grid Interconnections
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

    // Instantiate 16 PEs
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
    // 3. Output De-skew Buffers (Col j delayed by (N - 1 - j) cycles)
    // =========================================================================
    // Bottom outputs exit at sum_v[N][c].
    // Col 0 exits earliest, needs (N-1) = 3 cycles delay to align with Col 3.

    // Col 0: 3 delays
    logic signed [ACC_W-1:0] deskew_c0 [0:2];
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            deskew_c0[0] <= '0;
            deskew_c0[1] <= '0;
            deskew_c0[2] <= '0;
        end else if (enable) begin
            deskew_c0[0] <= sum_v[N][0];
            deskew_c0[1] <= deskew_c0[0];
            deskew_c0[2] <= deskew_c0[1];
        end
    end

    // Col 1: 2 delays
    logic signed [ACC_W-1:0] deskew_c1 [0:1];
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            deskew_c1[0] <= '0;
            deskew_c1[1] <= '0;
        end else if (enable) begin
            deskew_c1[0] <= sum_v[N][1];
            deskew_c1[1] <= deskew_c1[0];
        end
    end

    // Col 2: 1 delay
    logic signed [ACC_W-1:0] deskew_c2;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) deskew_c2 <= '0;
        else if (enable) deskew_c2 <= sum_v[N][2];
    end

    // Pack aligned outputs
    assign acc_out[0*ACC_W +: ACC_W] = deskew_c0[2];
    assign acc_out[1*ACC_W +: ACC_W] = deskew_c1[1];
    assign acc_out[2*ACC_W +: ACC_W] = deskew_c2;
    assign acc_out[3*ACC_W +: ACC_W] = sum_v[N][3];

endmodule
