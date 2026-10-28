`timescale 1ns/1ps

module hbm2_model #(
    parameter int DATA_W          = 32,
    parameter int BURST_LEN       = 4,
    parameter int DEPTH_WORDS     = 65536,
    parameter int LATENCY_CYCLES  = 8,
    parameter int ADDR_W          =
        (DEPTH_WORDS <= 1) ? 1 : $clog2(DEPTH_WORDS),
    parameter int COUNT_W         =
        (LATENCY_CYCLES <= 1) ? 1 : $clog2(LATENCY_CYCLES + 1)
) (
    input  logic clk,
    input  logic rst_n,

    // One outstanding transaction at a time.
    input  logic                  req,
    input  logic                  write,
    input  logic [ADDR_W-1:0]     addr,
    input  logic [BURST_LEN*DATA_W-1:0] wr_data,

    output logic [BURST_LEN*DATA_W-1:0] rd_data,
    output logic                  busy,
    output logic                  ready,
    output logic                  error
);

    typedef enum logic {
        IDLE,
        WAIT_LATENCY
    } state_t;

    state_t state;

    logic [DATA_W-1:0] mem [0:DEPTH_WORDS-1];

    logic pending_write;
    logic [ADDR_W-1:0] pending_addr;
    logic [BURST_LEN*DATA_W-1:0] pending_wr_data;
    logic [COUNT_W-1:0] wait_count;

    assign busy = (state != IDLE);

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            state           <= IDLE;
            pending_write   <= 1'b0;
            pending_addr    <= '0;
            pending_wr_data <= '0;
            wait_count      <= '0;
            rd_data         <= '0;
            ready           <= 1'b0;
            error           <= 1'b0;
        end else begin
            // Response signals are pulses.
            ready <= 1'b0;
            error <= 1'b0;

            case (state)
                IDLE: begin
                    if (req) begin
                        if ((addr >= DEPTH_WORDS) ||
                            ((addr + BURST_LEN) > DEPTH_WORDS)) begin
                            ready <= 1'b1;
                            error <= 1'b1;
                        end else begin
                            pending_write   <= write;
                            pending_addr    <= addr;
                            pending_wr_data <= wr_data;
                            wait_count      <= LATENCY_CYCLES;
                            state            <= WAIT_LATENCY;
                        end
                    end
                end

                WAIT_LATENCY: begin
                    if (wait_count > 1) begin
                        wait_count <= wait_count - 1'b1;
                    end else begin
                        for (int i = 0; i < BURST_LEN; i++) begin
                            if (pending_write) begin
                                mem[pending_addr + i] <=
                                    pending_wr_data[i*DATA_W +: DATA_W];
                            end else begin
                                rd_data[i*DATA_W +: DATA_W] <=
                                    mem[pending_addr + i];
                            end
                        end

                        ready <= 1'b1;
                        state <= IDLE;
                    end
                end

                default: state <= IDLE;
            endcase
        end
    end

endmodule
