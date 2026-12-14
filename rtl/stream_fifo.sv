`timescale 1ns/1ps
`default_nettype none

// Synchronous ready/valid FIFO without combinational bypass.
// in_ready  = space exists before the edge (independent of in_valid and out_ready).
// out_valid = FIFO non-empty, outside reset. Push and pop may happen in the same cycle
// whenever 0 < count < DEPTH; pointers wrap explicitly so any DEPTH >= 2 works.
module stream_fifo #(
    parameter int WIDTH = 27,
    parameter int DEPTH = 4
) (
    input  wire logic             clk,
    input  wire logic             rst_n,
    input  wire logic             in_valid,
    output logic             in_ready,
    input  wire logic [WIDTH-1:0] in_data,
    output logic             out_valid,
    input  wire logic             out_ready,
    output logic [WIDTH-1:0] out_data
);
    localparam int PW = (DEPTH > 2) ? $clog2(DEPTH) : 1;
    localparam int CW = $clog2(DEPTH + 1);
    localparam logic [PW-1:0] LAST_PTR = DEPTH - 1;
    localparam logic [CW-1:0] FULL     = DEPTH;

    // synthesis translate_off
    initial begin
        if (DEPTH < 2 || WIDTH < 1) begin
            $display("ERROR: stream_fifo requires DEPTH >= 2 and WIDTH >= 1 (DEPTH=%0d WIDTH=%0d)", DEPTH, WIDTH);
            $finish;
        end
    end
    // synthesis translate_on

    logic [WIDTH-1:0] mem [0:DEPTH-1];
    logic [PW-1:0]    wr_ptr, rd_ptr;
    logic [CW-1:0]    count;
    logic             push, pop;

    assign in_ready  = rst_n && (count != FULL);
    assign out_valid = rst_n && (count != '0);
    assign out_data  = mem[rd_ptr];
    assign push      = in_valid && in_ready;
    assign pop       = out_valid && out_ready;

    always_ff @(posedge clk) begin
        if (push) mem[wr_ptr] <= in_data;
    end

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            wr_ptr <= '0;
            rd_ptr <= '0;
            count  <= '0;
        end else begin
            if (push) wr_ptr <= (wr_ptr == LAST_PTR) ? '0 : wr_ptr + 1'b1;
            if (pop)  rd_ptr <= (rd_ptr == LAST_PTR) ? '0 : rd_ptr + 1'b1;
            if (push && !pop)      count <= count + 1'b1;
            else if (pop && !push) count <= count - 1'b1;
        end
    end
endmodule

`default_nettype wire
