`timescale 1ns/1ps

module tpu_systolic4_top (
    input  logic clk,
    input  logic rst_n,
    input  logic enable,
    input  logic clear_acc,
    input  logic capture_results,

    input  logic [31:0] a_in,
    input  logic [31:0] b_in,

    input  logic [3:0] result_index,
    output logic [31:0] result_data,
    output logic result_valid
);

    logic [511:0] acc_out_internal;
    logic [511:0] result_buffer;

    systolic_array #(
        .N(4),
        .DATA_W(8),
        .ACC_W(32)
    ) u_array (
        .clk(clk),
        .rst_n(rst_n),
        .enable(enable),
        .clear_acc(clear_acc),
        .a_in(a_in),
        .b_in(b_in),
        .acc_out(acc_out_internal)
    );

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            result_buffer <= '0;
            result_valid <= 1'b0;
        end else if (capture_results) begin
            result_buffer <= acc_out_internal;
            result_valid <= 1'b1;
        end
    end

    always_comb begin
        result_data = '0;
        if (result_valid && result_index < 16)
            result_data = result_buffer[result_index*32 +: 32];
    end

endmodule
