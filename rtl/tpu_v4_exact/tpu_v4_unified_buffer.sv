`timescale 1ns/1ps

// ============================================================================
// Google TPU v4 Unified Buffer (Activation / Vector Memory)
// ============================================================================

module tpu_v4_unified_buffer #(
    parameter int DEPTH   = 64,
    parameter int N       = 4,
    parameter int DATA_W  = 8,
    parameter int ADDR_W  = $clog2(DEPTH),
    parameter int VEC_W   = N * DATA_W
) (
    input  logic                 clk,
    input  logic                 rst_n,

    // Port A: Read interface
    input  logic                 rd_en,
    input  logic [ADDR_W-1:0]    rd_addr,
    output logic [VEC_W-1:0]     rd_data,

    // Port B: Write interface
    input  logic                 wr_en,
    input  logic [ADDR_W-1:0]    wr_addr,
    input  logic [VEC_W-1:0]     wr_data
);

    logic [VEC_W-1:0] mem [0:DEPTH-1];
    integer i;

    initial begin
        for (i = 0; i < DEPTH; i++) begin
            mem[i] = '0;
        end
    end

    always_ff @(posedge clk) begin
        if (wr_en) begin
            mem[wr_addr] <= wr_data;
        end
    end

    // Continuous read
    assign rd_data = rd_en ? mem[rd_addr] : '0;

endmodule
