`timescale 1ns/1ps

module systolic_array_buffered_top #(
    parameter int N      = 16,
    parameter int DATA_W = 8,
    parameter int ACC_W  = 32,
    parameter int NUM_RESULTS = N*N,
    parameter int IDX_W =
        (NUM_RESULTS <= 1) ? 1 : $clog2(NUM_RESULTS)
) (
    input  logic clk,
    input  logic rst_n,

    // Systolic array controls
    input  logic enable,
    input  logic clear_acc,

    // Capture all accumulated results into internal storage
    input  logic capture_results,

    // Streaming operands
    input  logic [N*DATA_W-1:0] a_in,
    input  logic [N*DATA_W-1:0] b_in,

    // Indexed result read interface
    input  logic [IDX_W-1:0] result_index,
    output logic [ACC_W-1:0] result_data,
    output logic result_valid
);

    localparam int TOTAL_RESULT_W = NUM_RESULTS * ACC_W;

    logic [TOTAL_RESULT_W-1:0] acc_out_internal;
    logic [TOTAL_RESULT_W-1:0] result_buffer;

    // Existing compute array remains unchanged.
    systolic_array #(
        .N(N),
        .DATA_W(DATA_W),
        .ACC_W(ACC_W)
    ) u_systolic_array (
        .clk(clk),
        .rst_n(rst_n),
        .enable(enable),
        .clear_acc(clear_acc),
        .a_in(a_in),
        .b_in(b_in),
        .acc_out(acc_out_internal)
    );

    // Internal snapshot buffer: NUM_RESULTS accumulators.
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            result_buffer <= '0;
            result_valid  <= 1'b0;
        end else if (capture_results) begin
            result_buffer <= acc_out_internal;
            result_valid  <= 1'b1;
        end
    end

    // Expose one result word at a time.
    always_comb begin
        result_data = '0;

        if (result_valid && (result_index < NUM_RESULTS)) begin
            result_data =
                result_buffer[result_index*ACC_W +: ACC_W];
        end
    end

endmodule
