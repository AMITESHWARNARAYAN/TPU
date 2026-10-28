`timescale 1ns/1ps

module processing_element #(
    parameter int DATA_W = 8,
    parameter int ACC_W  = 32
) (
    input  logic                     clk,
    input  logic                     rst_n,
    input  logic                     enable,
    input  logic                     clear_acc,

    input  logic signed [DATA_W-1:0] a_in,
    input  logic signed [DATA_W-1:0] b_in,

    output logic signed [DATA_W-1:0] a_out,
    output logic signed [DATA_W-1:0] b_out,

    output logic signed [ACC_W-1:0]  acc_out
);

    logic signed [ACC_W-1:0] acc;
    logic signed [(2*DATA_W)-1:0] product;

    assign product = a_in * b_in;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            a_out <= '0;
            b_out <= '0;
            acc   <= '0;
        end
        else if (clear_acc) begin
            acc <= '0;

            // Keep the data pipeline operating during accumulator clear.
            a_out <= a_in;
            b_out <= b_in;
        end
        else if (enable) begin
            a_out <= a_in;
            b_out <= b_in;
            acc   <= acc + product;
        end
    end

    assign acc_out = acc;

endmodule
