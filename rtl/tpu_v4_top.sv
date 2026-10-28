`timescale 1ns/1ps

module tpu_v4_top #(
    parameter int MXU_N   = 16,
    parameter int MAX_DIM = 64,
    parameter int DATA_W  = 8,
    parameter int ACC_W   = 32,
    parameter int ADDR_W  = 32,
    parameter int DIM_W   = $clog2(MAX_DIM + 1)
) (
    input  logic clk,
    input  logic rst_n,

    // Simple host request/response bus
    input  logic              host_req,
    input  logic              host_wr,
    input  logic [ADDR_W-1:0] host_addr,
    input  logic [31:0]       host_wdata,
    output logic [31:0]       host_rdata,
    output logic              host_ready
);

    // Host interface -> matrix controller
    logic start;
    logic [DIM_W-1:0] matrix_m;
    logic [DIM_W-1:0] matrix_k;
    logic [DIM_W-1:0] matrix_n;

    logic operand_wr_en;
    logic operand_select;
    logic [DIM_W-1:0] operand_row;
    logic [DIM_W-1:0] operand_col;
    logic signed [DATA_W-1:0] operand_data;

    logic result_rd_en;
    logic [DIM_W-1:0] result_row;
    logic [DIM_W-1:0] result_col;
    logic signed [ACC_W-1:0] result_data;

    logic busy;
    logic done;
    logic error;

    tpu_host_interface #(
        .MAX_DIM(MAX_DIM),
        .DATA_W(DATA_W),
        .ACC_W(ACC_W),
        .ADDR_W(ADDR_W),
        .DIM_W(DIM_W)
    ) u_host_interface (
        .clk(clk),
        .rst_n(rst_n),

        .req(host_req),
        .wr(host_wr),
        .addr(host_addr),
        .wdata(host_wdata),
        .rdata(host_rdata),
        .ready(host_ready),

        .busy(busy),
        .done(done),
        .error(error),

        .start(start),
        .matrix_m(matrix_m),
        .matrix_k(matrix_k),
        .matrix_n(matrix_n),

        .operand_wr_en(operand_wr_en),
        .operand_select(operand_select),
        .operand_row(operand_row),
        .operand_col(operand_col),
        .operand_data(operand_data),

        .result_rd_en(result_rd_en),
        .result_row(result_row),
        .result_col(result_col),
        .result_data(result_data)
    );

    matrix_controller #(
        .N(MXU_N),
        .MAX_DIM(MAX_DIM),
        .DATA_W(DATA_W),
        .ACC_W(ACC_W)
    ) u_matrix_controller (
        .clk(clk),
        .rst_n(rst_n),

        .start(start),
        .M(matrix_m),
        .K(matrix_k),
        .P(matrix_n),

        .host_wr_en(operand_wr_en),
        .host_wr_operand(operand_select),
        .host_wr_row(operand_row),
        .host_wr_col(operand_col),
        .host_wr_data(operand_data),

        .host_rd_en(result_rd_en),
        .host_rd_row(result_row),
        .host_rd_col(result_col),
        .host_rd_data(result_data),

        .busy(busy),
        .done(done),
        .error(error)
    );

endmodule
