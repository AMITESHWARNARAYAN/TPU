`timescale 1ns/1ps

// ============================================================================
// Google TPU v4 Exact Architecture Core (4x4 TensorCore Micro-Architecture)
// ============================================================================

module tpu_v4_core #(
    parameter int N         = 4,
    parameter int DATA_W    = 8,
    parameter int ACC_W     = 32,
    parameter int UB_DEPTH  = 64,
    parameter int WB_DEPTH  = 16,
    parameter int UB_ADDR_W = $clog2(UB_DEPTH),
    parameter int WB_ADDR_W = $clog2(WB_DEPTH),
    parameter int VEC_W     = N * DATA_W,
    parameter int ACC_VEC   = N * ACC_W
) (
    input  logic                                clk,
    input  logic                                rst_n,

    // Instruction Interface
    input  logic                                start,
    input  logic [2:0]                          opcode,
    input  logic [UB_ADDR_W-1:0]               src_ub_addr,
    input  logic [UB_ADDR_W-1:0]               dest_ub_addr,
    input  logic [WB_ADDR_W-1:0]               src_wb_addr,
    input  logic [3:0]                          k_length,
    input  logic [1:0]                          act_mode,
    input  logic [4:0]                          shift_amount,
    input  logic [ACC_VEC-1:0]                  bias_data,

    output logic                                busy,
    output logic                                done,

    // Host Access to Unified Buffer
    input  logic                                host_ub_wr,
    input  logic                                host_ub_rd,
    input  logic [UB_ADDR_W-1:0]               host_ub_addr,
    input  logic [VEC_W-1:0]                    host_ub_wdata,
    output logic [VEC_W-1:0]                    host_ub_rdata,

    // Host Access to Weight Buffer
    input  logic                                host_wb_wr,
    input  logic [WB_ADDR_W-1:0]               host_wb_addr,
    input  logic [VEC_W-1:0]                    host_wb_wdata
);

    typedef enum logic [2:0] {
        IDLE,
        LOAD_W_STREAM,
        LOAD_W_SWAP,
        MATMUL_EXEC,
        FINISH
    } state_t;

    state_t state;

    // Configuration registers
    logic [1:0]                  reg_act_mode;
    logic [4:0]                  reg_shift_amount;
    logic [ACC_VEC-1:0]          reg_bias;

    // Sub-unit control signals
    logic                        mxu_enable;
    logic                        weight_load_en;
    logic                        weight_swap;

    logic                        internal_ub_rd_en;
    logic [UB_ADDR_W-1:0]        internal_ub_rd_addr;
    logic                        internal_ub_wr_en;
    logic [UB_ADDR_W-1:0]        internal_ub_wr_addr;
    logic [VEC_W-1:0]            internal_ub_wr_data;

    logic                        wb_rd_en;
    logic [WB_ADDR_W-1:0]        wb_rd_addr;

    // Interconnect wires
    logic [VEC_W-1:0]            ub_rd_data;
    logic [VEC_W-1:0]            wb_rd_data;
    logic [ACC_VEC-1:0]          mxu_acc_out;
    logic [ACC_VEC-1:0]          vpu_acc_out;
    logic [VEC_W-1:0]            vpu_act_out;

    // Muxed UB interfaces
    logic                        muxed_ub_wr_en;
    logic [UB_ADDR_W-1:0]        muxed_ub_wr_addr;
    logic [VEC_W-1:0]            muxed_ub_wr_data;

    logic                        muxed_ub_rd_en;
    logic [UB_ADDR_W-1:0]        muxed_ub_rd_addr;

    assign muxed_ub_wr_en   = host_ub_wr ? 1'b1 : internal_ub_wr_en;
    assign muxed_ub_wr_addr = host_ub_wr ? host_ub_addr : internal_ub_wr_addr;
    assign muxed_ub_wr_data = host_ub_wr ? host_ub_wdata : internal_ub_wr_data;

    assign muxed_ub_rd_en   = host_ub_rd ? 1'b1 : internal_ub_rd_en;
    assign muxed_ub_rd_addr = host_ub_rd ? host_ub_addr : internal_ub_rd_addr;

    assign internal_ub_wr_data = vpu_act_out;

    // Systolic array latency parameter: diagonal input skew (N-1) + vertical propagation (N) = 2*N - 1
    localparam int LATENCY_OUT = 2 * N - 1;

    // Pipeline counters
    logic [7:0]           step_count;
    logic [8:0]           matmul_cycle;
    logic [7:0]           active_k;
    logic [UB_ADDR_W-1:0] reg_dest_ub;
    logic [WB_ADDR_W-1:0] base_wb_addr;

    // MXU input mux (zeros if not streaming activations)
    logic [VEC_W-1:0] mxu_act_in;
    assign mxu_act_in = (state == MATMUL_EXEC && step_count < active_k && internal_ub_rd_en) ? ub_rd_data : '0;

    // 1. Unified Buffer
    tpu_v4_unified_buffer #(
        .DEPTH(UB_DEPTH),
        .N(N),
        .DATA_W(DATA_W)
    ) u_unified_buffer (
        .clk(clk),
        .rst_n(rst_n),
        .rd_en(muxed_ub_rd_en),
        .rd_addr(muxed_ub_rd_addr),
        .rd_data(ub_rd_data),
        .wr_en(muxed_ub_wr_en),
        .wr_addr(muxed_ub_wr_addr),
        .wr_data(muxed_ub_wr_data)
    );

    assign host_ub_rdata = ub_rd_data;

    // 2. Weight Buffer
    tpu_v4_weight_buffer #(
        .DEPTH(WB_DEPTH),
        .N(N),
        .DATA_W(DATA_W)
    ) u_weight_buffer (
        .clk(clk),
        .rst_n(rst_n),
        .wr_en(host_wb_wr),
        .wr_addr(host_wb_addr),
        .wr_data(host_wb_wdata),
        .rd_en(wb_rd_en),
        .rd_addr(wb_rd_addr),
        .rd_data(wb_rd_data)
    );

    // 3. Matrix Multiply Unit (Weight-Stationary 4x4 Systolic Array)
    tpu_v4_systolic_array #(
        .N(N),
        .DATA_W(DATA_W),
        .ACC_W(ACC_W)
    ) u_mxu (
        .clk(clk),
        .rst_n(rst_n),
        .enable(mxu_enable),
        .weight_load_en(weight_load_en),
        .weight_swap(weight_swap),
        .weight_in(wb_rd_data),
        .act_in(mxu_act_in),
        .acc_out(mxu_acc_out)
    );

    // 4. Vector Processing Unit (VPU)
    tpu_v4_vpu #(
        .N(N),
        .DATA_W(DATA_W),
        .ACC_W(ACC_W)
    ) u_vpu (
        .clk(clk),
        .rst_n(rst_n),
        .enable(mxu_enable),
        .act_mode(reg_act_mode),
        .shift_amount(reg_shift_amount),
        .clip_val(32'sd6),
        .acc_in(mxu_acc_out),
        .bias_in(reg_bias),
        .vpu_acc_out(vpu_acc_out),
        .vpu_act_out(vpu_act_out)
    );

    // =========================================================================
    // FSM Control Logic
    // =========================================================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state               <= IDLE;
            busy                <= 1'b0;
            done                <= 1'b0;
            step_count          <= '0;
            matmul_cycle        <= '0;
            active_k            <= '0;
            reg_dest_ub         <= '0;
            base_wb_addr        <= '0;
            reg_act_mode        <= 2'b01; // Default ReLU
            reg_shift_amount    <= 5'd0;
            reg_bias            <= '0;

            mxu_enable          <= 1'b0;
            weight_load_en      <= 1'b0;
            weight_swap         <= 1'b0;
            internal_ub_rd_en   <= 1'b0;
            internal_ub_rd_addr <= '0;
            internal_ub_wr_en   <= 1'b0;
            internal_ub_wr_addr <= '0;
            wb_rd_en            <= 1'b0;
            wb_rd_addr          <= '0;
        end else begin
            done <= 1'b0;

            case (state)
                IDLE: begin
                    busy                <= 1'b0;
                    mxu_enable          <= 1'b0;
                    weight_load_en      <= 1'b0;
                    weight_swap         <= 1'b0;
                    internal_ub_rd_en   <= 1'b0;
                    internal_ub_wr_en   <= 1'b0;
                    wb_rd_en            <= 1'b0;
                    step_count          <= '0;
                    matmul_cycle        <= '0;

                    if (start) begin
                        busy <= 1'b1;
                        case (opcode)
                            3'b001: begin // LOAD_WEIGHTS
                                state          <= LOAD_W_STREAM;
                                base_wb_addr   <= src_wb_addr;
                                wb_rd_en       <= 1'b1;
                                wb_rd_addr     <= src_wb_addr + (N - 1);
                                weight_load_en <= 1'b1;
                                step_count     <= '0;
                            end

                            3'b010: begin // MATMUL
                                state               <= MATMUL_EXEC;
                                active_k            <= (k_length == 0) ? N[7:0] : k_length;
                                reg_dest_ub         <= dest_ub_addr;
                                mxu_enable          <= 1'b1;
                                internal_ub_rd_en   <= 1'b1;
                                internal_ub_rd_addr <= src_ub_addr;
                                step_count          <= '0;
                                matmul_cycle        <= '0;
                            end

                            3'b011: begin // SET_BIAS
                                reg_bias <= bias_data;
                                state    <= FINISH;
                            end

                            3'b100: begin // SET_VPU_CONFIG
                                reg_act_mode     <= act_mode;
                                reg_shift_amount <= shift_amount;
                                state            <= FINISH;
                            end

                            default: state <= IDLE;
                        endcase
                    end
                end

                LOAD_W_STREAM: begin
                    step_count <= step_count + 1'b1;

                    if (step_count < (N - 1)) begin
                        wb_rd_addr <= base_wb_addr + (N - 2 - step_count);
                    end

                    // Shift for exactly N cycles
                    if (step_count == (N - 1)) begin
                        wb_rd_en       <= 1'b0;
                        weight_load_en <= 1'b0;
                        weight_swap    <= 1'b1;
                        state          <= LOAD_W_SWAP;
                    end
                end

                LOAD_W_SWAP: begin
                    weight_swap <= 1'b0;
                    state       <= FINISH;
                end

                MATMUL_EXEC: begin
                    mxu_enable   <= 1'b1;
                    matmul_cycle <= matmul_cycle + 1'b1;

                    // Stream activations for active_k cycles
                    if (step_count < (active_k - 1)) begin
                        internal_ub_rd_en   <= 1'b1;
                        internal_ub_rd_addr <= internal_ub_rd_addr + 1'b1;
                        step_count          <= step_count + 1'b1;
                    end else begin
                        internal_ub_rd_en   <= 1'b0;
                    end

                    // Parameterized output writeback window (emerges at cycle 2*N-1)
                    if (matmul_cycle >= LATENCY_OUT && matmul_cycle < (LATENCY_OUT + active_k)) begin
                        internal_ub_wr_en   <= 1'b1;
                        internal_ub_wr_addr <= reg_dest_ub + (matmul_cycle - LATENCY_OUT);
                    end else begin
                        internal_ub_wr_en   <= 1'b0;
                    end

                    if (matmul_cycle == (LATENCY_OUT + 1 + active_k)) begin
                        state <= FINISH;
                    end
                end

                FINISH: begin
                    weight_swap       <= 1'b0;
                    mxu_enable        <= 1'b0;
                    internal_ub_wr_en <= 1'b0;
                    busy              <= 1'b0;
                    done              <= 1'b1;
                    state             <= IDLE;
                end
            endcase
        end
    end

endmodule
