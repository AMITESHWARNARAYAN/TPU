`timescale 1ns/1ps

module mac_unit #(
    parameter int DATA_W = 8,
    parameter int ACC_W  = 32
) (
    input  logic                     clk,
    input  logic                     rst_n,
    input  logic                     enable,
    input  logic                     clear_acc,

    input  logic signed [DATA_W-1:0] a,
    input  logic signed [DATA_W-1:0] b,

    output logic signed [ACC_W-1:0]  acc
);

    logic signed [(2*DATA_W)-1:0] product;

    // Combinational signed multiplication.
    always_comb begin
        product = a * b;
    end

    // Sequential accumulation.
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            acc <= '0;
        end
        else if (clear_acc) begin
            acc <= '0;
        end
        else if (enable) begin
            acc <= acc + product;
        end
    end

endmodule
