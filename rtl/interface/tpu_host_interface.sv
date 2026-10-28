`timescale 1ns/1ps

module tpu_host_interface #(
    parameter int MAX_DIM = 64,
    parameter int DATA_W  = 8,
    parameter int ACC_W   = 32,
    parameter int ADDR_W  = 32,
    parameter int DIM_W   = $clog2(MAX_DIM+1),
    parameter int INDEX_W = (MAX_DIM <= 1) ? 1 : $clog2(MAX_DIM*MAX_DIM)
) (
    input  logic clk,
    input  logic rst_n,

    input  logic              req,
    input  logic              wr,
    input  logic [ADDR_W-1:0] addr,
    input  logic [31:0]       wdata,
    output logic [31:0]       rdata,
    output logic              ready,

    input  logic busy,
    input  logic done,
    input  logic error,

    output logic start,
    output logic [DIM_W-1:0] matrix_m,
    output logic [DIM_W-1:0] matrix_k,
    output logic [DIM_W-1:0] matrix_n,

    output logic operand_wr_en,
    output logic operand_select,
    output logic [DIM_W-1:0] operand_row,
    output logic [DIM_W-1:0] operand_col,
    output logic signed [DATA_W-1:0] operand_data,

    output logic result_rd_en,
    output logic [DIM_W-1:0] result_row,
    output logic [DIM_W-1:0] result_col,
    input  logic signed [ACC_W-1:0] result_data
);

    localparam logic [ADDR_W-1:0] REG_CONTROL      = 'h00;
    localparam logic [ADDR_W-1:0] REG_STATUS       = 'h04;
    localparam logic [ADDR_W-1:0] REG_MATRIX_M     = 'h08;
    localparam logic [ADDR_W-1:0] REG_MATRIX_K     = 'h0C;
    localparam logic [ADDR_W-1:0] REG_MATRIX_N     = 'h10;
    localparam logic [ADDR_W-1:0] REG_DATA_IN      = 'h14;
    localparam logic [ADDR_W-1:0] REG_DATA_INDEX   = 'h18;
    localparam logic [ADDR_W-1:0] REG_RESULT_INDEX = 'h1C;
    localparam logic [ADDR_W-1:0] REG_RESULT_DATA  = 'h20;

    logic [31:0] data_index;
    logic [31:0] result_index;

    typedef enum logic [1:0] {
        IDLE,
        RESULT_WAIT,
        RESULT_RETURN
    } read_state_t;

    read_state_t read_state;
    assign result_row = result_index[INDEX_W-1:0] / MAX_DIM;
    assign result_col = result_index[INDEX_W-1:0] % MAX_DIM;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            matrix_m      <= '0;
            matrix_k      <= '0;
            matrix_n      <= '0;
            data_index    <= '0;
            result_index  <= '0;

            start         <= 1'b0;
            operand_wr_en <= 1'b0;
            operand_select <= 1'b0;
            operand_row   <= '0;
            operand_col   <= '0;
            operand_data  <= '0;

            result_rd_en  <= 1'b0;
            ready         <= 1'b0;
            rdata         <= '0;
            read_state    <= IDLE;
        end else begin
            start         <= 1'b0;
            operand_wr_en <= 1'b0;
            result_rd_en  <= 1'b0;
            ready         <= 1'b0;

            case (read_state)
                IDLE: begin
                    if (req) begin
                        if (wr) begin
                            ready <= 1'b1;

                            case (addr)
                                REG_CONTROL: begin
                                    if (wdata[0] && !busy)
                                        start <= 1'b1;
                                end

                                REG_MATRIX_M: matrix_m <= wdata[DIM_W-1:0];
                                REG_MATRIX_K: matrix_k <= wdata[DIM_W-1:0];
                                REG_MATRIX_N: matrix_n <= wdata[DIM_W-1:0];

                                REG_DATA_INDEX: data_index <= wdata;

                                REG_DATA_IN: begin
                                    operand_wr_en <= 1'b1;
                                    operand_select <= data_index[31];
                                    operand_row <=
                                        data_index[INDEX_W-1:0] / MAX_DIM;
                                    operand_col <=
                                        data_index[INDEX_W-1:0] % MAX_DIM;
                                    operand_data <= wdata[DATA_W-1:0];

                                    data_index[INDEX_W-1:0] <=
                                        data_index[INDEX_W-1:0] + 1'b1;
                                end

                                REG_RESULT_INDEX: result_index <= wdata;

                                default: ;
                            endcase
                        end else if (addr == REG_RESULT_DATA) begin
                            result_rd_en <= 1'b1;
                            read_state <= RESULT_WAIT;
                        end else begin
                            ready <= 1'b1;

                            case (addr)
                                REG_STATUS:
                                    rdata <= {29'b0, error, done, busy};
                                REG_MATRIX_M: rdata <= matrix_m;
                                REG_MATRIX_K: rdata <= matrix_k;
                                REG_MATRIX_N: rdata <= matrix_n;
                                REG_DATA_INDEX: rdata <= data_index;
                                REG_RESULT_INDEX: rdata <= result_index;
                                default: rdata <= 32'b0;
                            endcase
                        end
                    end
                end

                // The downstream synchronous memory samples result_rd_en
                // on the next clock edge.
                RESULT_WAIT: begin
                    read_state <= RESULT_RETURN;
                end

                // result_data is now updated by the downstream memory.
                RESULT_RETURN: begin
                    rdata <= result_data;
                    ready <= 1'b1;
                    read_state <= IDLE;
                end

                default: read_state <= IDLE;
            endcase
        end
    end

endmodule
