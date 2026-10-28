`timescale 1ns/1ps

module systolic_array #(
    parameter int N      = 16,
    parameter int DATA_W = 8,
    parameter int ACC_W  = 32
) (
    input  logic clk,
    input  logic rst_n,
    input  logic enable,
    input  logic clear_acc,

    // One activation input per row.
    input  logic [N*DATA_W-1:0] a_in,

    // One weight input per column.
    input  logic [N*DATA_W-1:0] b_in,

    // N*N accumulated results.
    output logic [N*N*ACC_W-1:0] acc_out
);

    logic signed [DATA_W-1:0] a_forward [0:N-1][0:N-1];
    logic signed [DATA_W-1:0] b_forward [0:N-1][0:N-1];
    logic signed [ACC_W-1:0]  accum     [0:N-1][0:N-1];

    for (genvar i = 0; i < N; i++) begin : gen_row
        for (genvar j = 0; j < N; j++) begin : gen_col

            logic signed [DATA_W-1:0] pe_a_in;
            logic signed [DATA_W-1:0] pe_b_in;

            if (j == 0) begin : gen_left_edge
                assign pe_a_in =
                    $signed(a_in[i*DATA_W +: DATA_W]);
            end else begin : gen_a_link
                assign pe_a_in = a_forward[i][j-1];
            end

            if (i == 0) begin : gen_top_edge
                assign pe_b_in =
                    $signed(b_in[j*DATA_W +: DATA_W]);
            end else begin : gen_b_link
                assign pe_b_in = b_forward[i-1][j];
            end

            processing_element #(
                .DATA_W(DATA_W),
                .ACC_W(ACC_W)
            ) pe (
                .clk(clk),
                .rst_n(rst_n),
                .enable(enable),
                .clear_acc(clear_acc),
                .a_in(pe_a_in),
                .b_in(pe_b_in),
                .a_out(a_forward[i][j]),
                .b_out(b_forward[i][j]),
                .acc_out(accum[i][j])
            );

            assign acc_out[(i*N+j)*ACC_W +: ACC_W] =
                accum[i][j];

        end
    end

endmodule
