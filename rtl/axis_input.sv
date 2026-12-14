`timescale 1ns/1ps
`default_nettype none

// Request decoder and atomic fan-out.
// Word 0: [31:24] opcode 1, [23:16] frame_id, [15:0] length 128, TLAST low.
// Words 1..256: [31:17] zero, [16] channel alternating 0,1, [15:0] sample, TLAST only on word 256.
// Each legal sample becomes one S token offered to both FIFOs in the same cycle; the word is
// accepted only when both FIFOs are ready, which relies on FIFO readiness not depending on valid.
// A violation drops the offending word, latches protocol_error and blocks input until reset.
// After word 256 no header is accepted until frame_done (final response handshake) has been seen.
module axis_input (
    input  wire logic        clk,
    input  wire logic        rst_n,
    input  wire logic        s_axis_tvalid,
    output logic        s_axis_tready,
    input  wire logic [31:0] s_axis_tdata,
    input  wire logic        s_axis_tlast,
    output logic        lo_valid,
    input  wire logic        lo_ready,
    output logic [26:0] lo_data,
    output logic        hi_valid,
    input  wire logic        hi_ready,
    output logic [26:0] hi_data,
    input  wire logic        frame_done,
    output logic        protocol_error
);
    localparam logic [1:0] ST_HEADER  = 2'd0;
    localparam logic [1:0] ST_SAMPLES = 2'd1;
    localparam logic [1:0] ST_WAIT    = 2'd2;
    localparam logic [1:0] ST_ERROR   = 2'd3;

    logic [1:0] state;
    logic [7:0] frame_id_q;
    logic [7:0] sample_idx;  // word number - 1 of the next sample word
    logic       error_q;

    logic both_ready, ax_fire, last_sample, hdr_legal, smp_legal, forward;
    assign both_ready  = lo_ready && hi_ready;
    assign last_sample = (sample_idx == 8'd255);
    assign hdr_legal   = (s_axis_tdata[31:24] == 8'd1) && (s_axis_tdata[15:0] == 16'd128) && !s_axis_tlast;
    assign smp_legal   = (s_axis_tdata[31:17] == 15'd0) && (s_axis_tdata[16] == sample_idx[0])
                         && (s_axis_tlast == last_sample);

    assign s_axis_tready = rst_n && ((state == ST_HEADER) || ((state == ST_SAMPLES) && both_ready));
    assign ax_fire       = s_axis_tvalid && s_axis_tready;
    assign forward       = rst_n && (state == ST_SAMPLES) && s_axis_tvalid && both_ready && smp_legal;

    assign lo_valid = forward;
    assign hi_valid = forward;
    assign lo_data  = {frame_id_q, s_axis_tdata[16], (sample_idx == 8'd0), (sample_idx >= 8'd254), s_axis_tdata[15:0]};
    assign hi_data  = lo_data;
    assign protocol_error = error_q;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            state      <= ST_HEADER;
            frame_id_q <= '0;
            sample_idx <= '0;
            error_q    <= 1'b0;
        end else begin
            case (state)
                ST_HEADER: begin
                    if (ax_fire) begin
                        if (hdr_legal) begin
                            frame_id_q <= s_axis_tdata[23:16];
                            sample_idx <= '0;
                            state      <= ST_SAMPLES;
                        end else begin
                            error_q <= 1'b1;
                            state   <= ST_ERROR;
                        end
                    end
                end
                ST_SAMPLES: begin
                    if (ax_fire) begin
                        if (smp_legal) begin
                            sample_idx <= sample_idx + 8'd1;
                            if (last_sample) state <= ST_WAIT;
                        end else begin
                            error_q <= 1'b1;
                            state   <= ST_ERROR;
                        end
                    end
                end
                ST_WAIT: begin
                    if (frame_done) state <= ST_HEADER;
                end
                default: begin
                end
            endcase
        end
    end
endmodule

`default_nettype wire
