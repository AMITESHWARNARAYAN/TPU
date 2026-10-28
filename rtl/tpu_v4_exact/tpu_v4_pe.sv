`timescale 1ns/1ps

// ============================================================================
// Google TPU v4 Processing Element (PE)
// ============================================================================

module tpu_v4_pe #(
    parameter int DATA_W = 8,
    parameter int ACC_W  = 32
) (
    input  logic                     clk,
    input  logic                     rst_n,
    input  logic                     enable,

    // Weight loading & double-buffering
    input  logic                     weight_load_en,
    input  logic                     weight_swap,
    input  logic signed [DATA_W-1:0] weight_in,
    output logic signed [DATA_W-1:0] weight_out,

    // Horizontal activation streaming
    input  logic signed [DATA_W-1:0] act_in,
    output logic signed [DATA_W-1:0] act_out,

    // Vertical partial-sum accumulation
    input  logic signed [ACC_W-1:0]  sum_in,
    output logic signed [ACC_W-1:0]  sum_out
);

    logic signed [DATA_W-1:0] weight_shadow;
    logic signed [DATA_W-1:0] weight_active;

    logic signed [(2*DATA_W)-1:0] product;
    assign product = act_in * weight_active;

    // Weight double-buffering logic
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            weight_shadow <= '0;
            weight_active <= '0;
        end else begin
            if (weight_load_en) begin
                weight_shadow <= weight_in;
            end
            if (weight_swap) begin
                weight_active <= weight_shadow;
            end
        end
    end

    // Direct shift-chain output (1 flip-flop per PE stage)
    assign weight_out = weight_shadow;

    // Systolic datapath registers
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            act_out <= '0;
            sum_out <= '0;
        end else if (enable) begin
            act_out <= act_in;
            sum_out <= sum_in + product;
        end
    end

endmodule
