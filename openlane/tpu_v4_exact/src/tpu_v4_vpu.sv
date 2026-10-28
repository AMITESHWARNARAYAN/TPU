`timescale 1ns/1ps

// ============================================================================
// Google TPU v4 Vector Processing Unit (VPU)
// ============================================================================

module tpu_v4_vpu #(
    parameter int N       = 4,
    parameter int DATA_W  = 8,
    parameter int ACC_W   = 32,
    parameter int VEC_W   = N * DATA_W,
    parameter int ACC_VEC = N * ACC_W
) (
    input  logic                 clk,
    input  logic                 rst_n,
    input  logic                 enable,

    // Controls
    input  logic [1:0]           act_mode,      // 00: pass, 01: relu, 10: clipped relu
    input  logic [4:0]           shift_amount,  // Scaling right-shift
    input  logic signed [ACC_W-1:0] clip_val,   // Max clip threshold

    // Inputs from MXU and Bias register
    input  logic [ACC_VEC-1:0]   acc_in,
    input  logic [ACC_VEC-1:0]   bias_in,

    // Outputs
    output logic [ACC_VEC-1:0]   vpu_acc_out,   // 32-bit post-activation
    output logic [VEC_W-1:0]     vpu_act_out    // Re-quantized 8-bit output
);

    genvar i;
    generate
        for (i = 0; i < N; i++) begin : gen_vpu_lane
            wire signed [ACC_W-1:0]  lane_acc_in  = acc_in[i*ACC_W +: ACC_W];
            wire signed [ACC_W-1:0]  lane_bias_in = bias_in[i*ACC_W +: ACC_W];

            logic signed [ACC_W-1:0] biased_sum;
            logic signed [ACC_W-1:0] activated_val;
            logic signed [ACC_W-1:0] scaled_val;
            logic signed [DATA_W-1:0] quantized_val;

            // 1. Bias Addition
            assign biased_sum = lane_acc_in + lane_bias_in;

            // 2. Activation Function Selection
            always @(*) begin
                case (act_mode)
                    2'b01: begin // ReLU
                        activated_val = (biased_sum > 0) ? biased_sum : 32'sd0;
                    end
                    2'b10: begin // Clipped ReLU
                        if (biased_sum <= 0)
                            activated_val = 32'sd0;
                        else if (biased_sum > clip_val)
                            activated_val = clip_val;
                        else
                            activated_val = biased_sum;
                    end
                    default: begin // Pass-through
                        activated_val = biased_sum;
                    end
                endcase
            end

            // 3. Scaling (Arithmetic Right Shift)
            assign scaled_val = activated_val >>> shift_amount;
            wire [7:0] scaled_low_byte = scaled_val[7:0];

            // 4. Saturation to 8-bit signed [-128, 127]
            always @(*) begin
                if (scaled_val > 32'sd127)
                    quantized_val = 8'sd127;
                else if (scaled_val < -32'sd128)
                    quantized_val = -8'sd128;
                else
                    quantized_val = scaled_low_byte;
            end

            // Registered outputs
            logic signed [ACC_W-1:0]  reg_acc_out;
            logic signed [DATA_W-1:0] reg_act_out;

            always_ff @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    reg_acc_out <= '0;
                    reg_act_out <= '0;
                end else if (enable) begin
                    reg_acc_out <= activated_val;
                    reg_act_out <= quantized_val;
                end
            end

            assign vpu_acc_out[i*ACC_W +: ACC_W]   = reg_acc_out;
            assign vpu_act_out[i*DATA_W +: DATA_W] = reg_act_out;
        end
    endgenerate

endmodule
